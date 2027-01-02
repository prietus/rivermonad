{-# LANGUAGE OverloadedStrings #-}
-- | The protocol engine: turns river events into window set changes and
-- pushes the window set to river at the end of every manage sequence.
module Rivermonad.Engine
  ( handleEvent
  , withFrameTimer
  , requestRestart
  , saveRestartState
  , loadRestartState
  , restartStateFile
  , Restored (..)
  , runIPCAction
  , applyRestoredLayouts
  ) where

import Control.Concurrent (MVar, forkIO, killThread, newEmptyMVar, takeMVar, threadDelay, tryPutMVar)
import Control.Concurrent.Chan (Chan, writeChan)
import qualified Control.Exception as E
import Control.Monad (filterM, forM, forM_, unless, when, void)
import qualified Data.ByteString.Char8 as BC
import Data.Char (digitToInt, isHexDigit)
import Data.List (elemIndex, isInfixOf, sortOn)
import qualified Data.Map.Strict as M
import Data.Maybe (fromMaybe, isJust)
import Data.Monoid (Endo (..))
import qualified Data.Set as S
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Word (Word32)
import GHC.Clock (getMonotonicTime)
import System.Directory (removeFile)
import System.Environment (lookupEnv)
import System.Exit (exitFailure, exitSuccess)
import System.FilePath ((</>))
import System.IO (hPutStrLn, stderr)

import Rivermonad.Core
import Rivermonad.Input (currentKeyboardLayout, handleInputEvent, nextKeyboardLayout, setupKeymap)
import qualified Rivermonad.JSON as J
import Rivermonad.Actions.CycleWS (nextWS, prevWS, toggleWS)
import Rivermonad.Layout (ChangeLayout (..), IncMasterN (..), JumpToLayout (..), Resize (..))
import Rivermonad.Operations
import Rivermonad.Shadows (drawShadows, dropShadow, handleShadowEvent, shadowRgb, shadowWanted, syncShadows)
import Rivermonad.DropPreview (forgetPreview, syncPreview)
import Rivermonad.Tabs (drawTabs, dropTabs, syncTabs)
import qualified Rivermonad.StackSet as W
import qualified Rivermonad.Util.ExtensibleState as XS
import Rivermonad.Wayland.Protocol
import Rivermonad.Wayland.Wire

------------------------------------------------------------------------------
-- Dispatch

-- | Run the user's 'handleEventHook' first; it may veto default handling.
handleEvent :: Event -> X ()
handleEvent ev = do
  hook <- asks (handleEventHook . config)
  continue <- userCodeDef (All True) (hook ev)
  when (getAll continue || critical ev) (defaultHandler ev)
  where
    -- Skipping these would freeze or desynchronise the session.
    critical = \case
      EvWlDisplay {} -> True
      EvRiverWindowManagerV1 _ e -> case e of
        RiverWindowManagerV1ManageStart -> True
        RiverWindowManagerV1RenderStart -> True
        RiverWindowManagerV1Finished -> True
        RiverWindowManagerV1Unavailable -> True
        RiverWindowManagerV1Window _ -> True
        RiverWindowManagerV1Output _ -> True
        RiverWindowManagerV1Seat _ -> True
        _ -> False
      EvRiverWindowV1 _ RiverWindowV1Closed -> True
      EvRiverOutputV1 _ RiverOutputV1Removed -> True
      EvRiverSeatV1 _ RiverSeatV1Removed -> True
      _ -> False

defaultHandler :: Event -> X ()
defaultHandler ev = case ev of
  EvWlDisplay _ (WlDisplayError o code msg) -> io $ do
    hPutStrLn stderr ("rivermonad: protocol error on " ++ show o ++ " (code "
                      ++ show code ++ "): " ++ BC.unpack msg)
    exitFailure
  EvWlDisplay _ (WlDisplayDeleteId i) -> withConn (\c -> forgetObject c (ObjectId i))
  EvWlRegistry _ (WlRegistryGlobal n iface v) ->
    modify $ \s -> s { registryGlobals = M.insert n (iface, v) (registryGlobals s) }
  EvWlRegistry _ (WlRegistryGlobalRemove n) ->
    modify $ \s -> s { registryGlobals = M.delete n (registryGlobals s) }
  EvWlOutput o (WlOutputName n) ->
    modify $ \s -> s { outputs = M.map (\oi -> if fmap fst (oiWlOutput oi) == Just o
                                                then oi { oiName = Just (utf8 n) } else oi) (outputs s) }
  EvWlOutput o (WlOutputScale n) ->
    modify $ \s -> s { outputs = M.map (\oi -> if fmap fst (oiWlOutput oi) == Just o
                                                then oi { oiScale = max 1 (fi n) } else oi) (outputs s) }
  EvWlOutput {} -> pure ()
  EvWlCallback o _ -> withConn (\c -> forgetObject c o)
  EvRiverFxV1 _ (RiverFxV1TextCursor x y w h) ->
    modify $ \s -> s { textCursor = Just (Rectangle (fi x) (fi y) (fi w) (fi h)) }
  EvRiverFxV1 _ RiverFxV1TextCursorGone -> modify $ \s -> s { textCursor = Nothing }
  -- A window rang the bell or asked to be activated: it is urgent until
  -- it gets the focus. This is not a manage sequence: tell the bars now.
  EvRiverFxV1 _ (RiverFxV1Attention w _) -> do
    ws <- gets windowset
    when (W.member w ws && W.peek ws /= Just w) $ do
      modify $ \s -> s { urgent = S.insert w (urgent s) }
      catchX publishState (pure ())
  EvRiverWindowManagerV1 _ e -> onManager e
  EvRiverWindowV1 w e -> onWindow w e
  EvRiverOutputV1 o e -> onOutput o e
  EvRiverSeatV1 s e -> onSeat s e
  EvRiverXkbBindingV1 b RiverXkbBindingV1Pressed -> do
    act <- gets (M.lookup b . keyActions)
    forM_ act queue'
  EvRiverXkbBindingV1 {} -> pure ()
  EvRiverPointerBindingV1 b RiverPointerBindingV1Pressed -> do
    act <- gets (M.lookup b . pointerActions)
    forM_ act $ \(seat, f) -> do
      pw <- gets (\st -> M.lookup seat (seats st) >>= siPointerWindow)
      forM_ pw (queue' . f)
  EvRiverPointerBindingV1 {} -> pure ()
  EvRiverXkbBindingsSeatV1 {} -> pure ()
  -- A gesture is its beginning: the action runs once, when the fingers
  -- have gone far enough, and what they do afterwards is not followed.
  EvRiverTouchGestureV1 t RiverTouchGestureV1Start -> do
    act <- gets (M.lookup t . touchActions)
    forM_ act queue'
  EvRiverTouchGestureV1 {} -> pure ()
  EvRiverLayerShellOutputV1 lo (RiverLayerShellOutputV1NonExclusiveArea x y w h) ->
    modify $ \st -> st
      { outputs = M.map (\oi -> if oiLayerShell oi == Just lo
                                  then oi { oiUsable = Just (Rectangle (fi x) (fi y) (fi w) (fi h)) }
                                  else oi) (outputs st)
      , outputsDirty = True }
  EvRiverLayerShellSeatV1 ls e -> do
    -- Only an exclusive surface (a launcher, the lock) keeps the keyboard
    -- whatever we ask. One with non-exclusive focus (a panel that was
    -- clicked) holds it until we give it to a window again, so we must stay
    -- free to do that: river tells us nothing more until we have.
    let exclusive = case e of
          RiverLayerShellSeatV1FocusExclusive -> True
          _ -> False
        released = case e of
          RiverLayerShellSeatV1FocusNone -> True
          _ -> False
    modifySeats (\si -> if siLayerSeat si == Just ls
                          then si { siLayerFocus = exclusive
                                  -- force focus to be re-sent once the layer surface lets go
                                  , siFocused = if released then Nothing else siFocused si }
                          else si)
  ev' -> do
    mine <- handleShadowEvent ev'
    unless mine (void (handleInputEvent ev'))
    -- Layout switches don't start a manage sequence: publish them now so
    -- bars follow (publishState only sends when something changed).
    case ev' of
      EvRiverXkbKeyboardV1 {} -> catchX publishState (pure ())
      _ -> pure ()

-- | Queue without sending manage_dirty: every event we queue from is
-- already followed by a manage_start.
queue' :: X () -> X ()
queue' a = modify $ \s -> s { pending = a : pending s }

-- | Wayland strings are UTF-8.
utf8 :: BC.ByteString -> String
utf8 = T.unpack . TE.decodeUtf8Lenient

withConn :: (Conn -> IO a) -> X a
withConn f = asks conn >>= io . f

fi :: (Integral a, Num b) => a -> b
fi = fromIntegral

modifySeats :: (SeatInfo -> SeatInfo) -> X ()
modifySeats f = modify $ \st -> st { seats = M.map f (seats st) }

modifyInfo :: Window -> (WindowInfo -> WindowInfo) -> X ()
modifyInfo w f = modify $ \st -> st { windowInfo = M.adjust f w (windowInfo st) }

------------------------------------------------------------------------------
-- river_window_manager_v1

onManager :: RiverWindowManagerV1Event -> X ()
onManager e = case e of
  RiverWindowManagerV1Unavailable -> io $ do
    hPutStrLn stderr "rivermonad: window management unavailable (is another window manager running?)"
    exitFailure
  RiverWindowManagerV1Finished -> do
    r <- gets restarting
    g <- asks globals
    withConn $ \c -> do
      riverWindowManagerV1Destroy c (gWm g)
      flush c
    io (if r then E.throwIO RestartNow else exitSuccess)
  RiverWindowManagerV1ManageStart -> onManageStart
  RiverWindowManagerV1RenderStart -> onRenderStart
  RiverWindowManagerV1SessionLocked -> modify $ \s -> s { sessionLocked = True }
  RiverWindowManagerV1SessionUnlocked -> do
    modify $ \s -> s { sessionLocked = False }
    -- river took the keyboard from every window to lock, and gives it back
    -- to none of them
    modifySeats (\si -> si { siFocused = Nothing })
  RiverWindowManagerV1Window w -> do
    -- A new node can start anywhere, even above an unchanged visible stack.
    XS.put (StackingOrder [])
    node <- withConn (\c -> riverWindowV1GetNode c w)
    modify $ \s -> s { windowInfo = M.insert w (emptyWindowInfo node) (windowInfo s)
                     , newWindows = w : newWindows s }
  RiverWindowManagerV1Output o -> do
    ls <- asks (gLayerShell . globals)
    lso <- case ls of
      Just l -> Just <$> withConn (\c -> riverLayerShellV1GetOutput c l o)
      Nothing -> pure Nothing
    modify $ \s -> s { outputs = M.insert o (OutputInfo Nothing Nothing Nothing lso Nothing Nothing False 1) (outputs s)
                     , outputsDirty = True }
  RiverWindowManagerV1Seat s -> setupSeat s

------------------------------------------------------------------------------
-- river_window_v1

onWindow :: Window -> RiverWindowV1Event -> X ()
onWindow w e = case e of
  RiverWindowV1Closed -> windowClosed w
  RiverWindowV1DimensionsHint a b c d ->
    modifyInfo w (\i -> i { wiMinSize = (fi a, fi b), wiMaxSize = (fi c, fi d) })
  RiverWindowV1Dimensions width height ->
    modifyInfo w (\i -> i { wiDims = Just (fi width, fi height) })
  RiverWindowV1AppId s -> modifyInfo w (\i -> i { wiAppId = utf8 s })
  RiverWindowV1Title s -> modifyInfo w (\i -> i { wiTitle = utf8 s })
  RiverWindowV1Identifier s -> modifyInfo w (\i -> i { wiIdentifier = utf8 s })
  RiverWindowV1UnreliablePid p -> modifyInfo w (\i -> i { wiPid = if p > 0 then Just (fi p) else Nothing })
  RiverWindowV1Parent p ->
    modifyInfo w (\i -> i { wiParent = if p == nullObject then Nothing else Just p })
  RiverWindowV1DecorationHint h -> modifyInfo w (\i -> i { wiDecoration = fi h })
  RiverWindowV1PresentationHint h ->
    modifyInfo w (\i -> i { wiAsync = h == riverOutputV1PresentationModeAsync })
  RiverWindowV1FullscreenRequested _ ->
    modify $ \s -> s { fullscreen = S.insert w (fullscreen s) }
  RiverWindowV1ExitFullscreenRequested ->
    modify $ \s -> s { fullscreen = S.delete w (fullscreen s) }
  -- Client side decorations asking to be dragged: only for floating windows.
  RiverWindowV1PointerMoveRequested _ -> queue' (whenFloating w (startDrag DragMove w))
  RiverWindowV1PointerResizeRequested _ _ -> queue' (whenFloating w (startDrag DragResize w))
  _ -> pure ()

whenFloating :: Window -> X () -> X ()
whenFloating w a = do
  f <- gets (M.member w . W.floating . windowset)
  when f a

windowClosed :: Window -> X ()
windowClosed w = do
  XS.put (StackingOrder [])
  info <- gets (M.lookup w . windowInfo)
  dropShadow w
  forgetPreview w
  dropTabs w
  withConn $ \c -> do
    forM_ info $ \i -> riverNodeV1Destroy c (wiNode i)
    riverWindowV1Destroy c w
  d <- gets drag
  when (fmap dragWindow d == Just w) (queue' endDrag)
  modify $ \s -> s
    { windowInfo = M.delete w (windowInfo s)
    , windowset = W.delete w (windowset s)
    , fullscreen = S.delete w (fullscreen s)
    , needsCenter = S.delete w (needsCenter s)
    , atTextCursor = S.delete w (atTextCursor s)
    , urgent = S.delete w (urgent s)
    , anims = M.delete w (anims s)
    , shownPos = M.delete w (shownPos s)
    , newWindows = filter (/= w) (newWindows s)
    , seats = M.map (\si -> si { siPointerWindow = if siPointerWindow si == Just w then Nothing else siPointerWindow si
                               , siFocused = if siFocused si == Just (Just w) then Nothing else siFocused si })
                    (seats s)
    }

------------------------------------------------------------------------------
-- river_output_v1

onOutput :: ObjectId -> RiverOutputV1Event -> X ()
onOutput o e = case e of
  RiverOutputV1Removed -> do
    oi <- gets (M.lookup o . outputs)
    withConn $ \c -> do
      forM_ (oi >>= oiLayerShell) (riverLayerShellOutputV1Destroy c)
      forM_ (oi >>= oiWlOutput) $ \(wo, v) ->
        if v >= 3 then wlOutputRelease c wo else forgetObject c wo
      riverOutputV1Destroy c o
    modify $ \s -> s { outputs = M.delete o (outputs s), outputsDirty = True
                     , layerDefault = if layerDefault s == Just o then Nothing else layerDefault s }
  -- Bind the matching wl_output to learn the connector name (for bars).
  RiverOutputV1WlOutput name -> do
    gl <- gets (M.lookup name . registryGlobals)
    reg <- asks (gRegistry . globals)
    forM_ gl $ \(iface, v) -> when (iface == wlOutputInterface) $ do
      let v' = min v 4
      wo <- withConn (\c -> wlRegistryBind c reg name wlOutputInterface v')
      modify $ \s -> s { outputs = M.adjust (\i -> i { oiWlOutput = Just (wo, v') }) o (outputs s) }
  RiverOutputV1Position x y -> upd (\i -> i { oiPos = Just (fi x, fi y) })
  RiverOutputV1Dimensions w h -> upd (\i -> i { oiDims = Just (fi w, fi h) })
  _ -> pure ()
  where
    upd f = modify $ \s -> s { outputs = M.adjust f o (outputs s), outputsDirty = True }

-- | Rebuild the screens of the window set from river's outputs.
reconcileOutputs :: X ()
reconcileOutputs = do
  outs <- gets outputs
  let sds = sortOn (\sd -> let r = sdRect sd in (rect_x r, rect_y r))
              [ SD o (fromMaybe full (oiUsable oi))
              | (o, oi) <- M.toList outs
              , Just (x, y) <- [oiPos oi]
              , Just (w, h) <- [oiDims oi]
              , let full = Rectangle x y w h ]
  had <- gets haveScreens
  ws <- gets windowset
  case sds of
    [] -> modify $ \s -> s { haveScreens = False, outputsDirty = False }
    _ -> do
      let old = map (sdOutput . W.screenDetail) (W.screens ws)
          ws'
            | had && S.fromList old == S.fromList (map sdOutput sds) =
                -- Same outputs, maybe resized/moved/new bars: update in place.
                let byOut = M.fromList [ (sdOutput sd, sd) | sd <- sds ]
                    upd scr = scr { W.screenDetail = M.findWithDefault (W.screenDetail scr) (sdOutput (W.screenDetail scr)) byOut }
                in ws { W.current = upd (W.current ws), W.visible = map upd (W.visible ws) }
            | otherwise = rescreen sds ws
      modify $ \s -> s { windowset = ws', haveScreens = True, outputsDirty = False }
      rv <- gets restoreView
      forM_ rv $ \t -> do
        windows (W.view t)
        modify $ \s -> s { restoreView = Nothing }

rescreen :: [ScreenDetail] -> WindowSet -> WindowSet
rescreen sds ws =
  let cur = W.currentTag ws
      allWs = map W.workspace (W.screens ws) ++ W.hidden ws
      n = min (length sds) (length allWs)
      (shown, rest) = splitAt n allWs
  in case zipWith3 W.Screen shown [0 ..] (take n sds) of
       (a : as) -> W.view cur ws { W.current = a, W.visible = as, W.hidden = rest }
       [] -> ws

------------------------------------------------------------------------------
-- river_seat_v1

setupSeat :: ObjectId -> X ()
setupSeat s = do
  cfg <- asks config
  g <- asks globals
  c <- asks conn
  ks <- io $ mapM (\((m, k), act) -> (\b -> (b, act)) <$> riverXkbBindingsV1GetXkbBinding c (gXkb g) s k m)
                  (M.toList (keys cfg cfg))
  ps <- io $ mapM (\((m, btn), act) -> (\b -> (b, (s, act))) <$> riverSeatV1GetPointerBinding c s btn m)
                  (M.toList (mouseBindings cfg cfg))
  lseat <- io $ mapM (\l -> riverLayerShellV1GetSeat c l s) (gLayerShell g)
  -- touch gestures: only with a river that has them, and only if some are wanted
  tseat <- case (gTouch g, touchBindings cfg) of
    (Just t, _ : _) -> io $ do
      ts <- riverTouchGesturesV1GetSeat c t s
      riverTouchGesturesSeatV1SetArbitrationTimeout c ts touchArbitration
      pure (Just ts)
    _ -> pure Nothing
  gs <- io $ forM (maybe [] (const (touchBindings cfg)) tseat) $ \(tg, act) -> do
    o <- riverTouchGesturesSeatV1GetGesture c (fromMaybe nullObject tseat) (fi (max 1 (touchFingers tg)))
    pure (o, tg, act)
  modify $ \st -> st
    { keyActions = M.union (M.fromList ks) (keyActions st)
    , pointerActions = M.union (M.fromList ps) (pointerActions st)
    , touchActions = M.union (M.fromList [ (o, act) | (o, _, act) <- gs ]) (touchActions st)
    , seats = M.insert s SeatInfo
        { siBindings = map fst ks ++ map fst ps
        , siEnabled = False
        , siPointerWindow = Nothing
        , siPointerPos = Nothing
        , siPosAtLayout = Nothing
        , siFocused = Nothing
        , siLayerSeat = lseat
        , siLayerFocus = False
        , siTouchSeat = tseat
        , siGestures = [ (o, tg) | (o, tg, _) <- gs ]
        } (seats st)
    }

-- | How long river waits, from the first finger down, to see whether a
-- touch is a gesture before it gives it to the window (milliseconds). A
-- tap is not held back: lifting the finger ends the wait.
touchArbitration :: Word32
touchArbitration = 180

touchFingers :: TouchGesture -> Int
touchFingers g = case g of
  TouchSwipe n _ -> n
  TouchEdge n _ -> n
  TouchPinchIn n -> max 2 n
  TouchPinchOut n -> max 2 n

-- | Say to river what a gesture takes. Distances are in logical pixels.
-- Part of a manage sequence.
configureGesture :: Conn -> ObjectId -> TouchGesture -> IO ()
configureGesture c o g = case g of
  TouchSwipe _ d -> riverTouchGestureV1SetDirection c o (dir d) 48
  TouchEdge _ e -> do
    riverTouchGestureV1SetEdge c o (edge e) 24
    riverTouchGestureV1SetDirection c o (dir (away e)) 32
  -- the scale is 1 while the fingers keep their distance
  TouchPinchIn _ -> riverTouchGestureV1SetThresholdScale c o 0.75 1000
  TouchPinchOut _ -> riverTouchGestureV1SetThresholdScale c o 0.001 1.3
  where
    dir d = case d of
      TouchUp -> riverTouchGestureV1DirectionUp
      TouchDown -> riverTouchGestureV1DirectionDown
      TouchLeft -> riverTouchGestureV1DirectionLeft
      TouchRight -> riverTouchGestureV1DirectionRight
    edge e = case e of
      TouchUp -> riverTouchGestureV1EdgeTop
      TouchDown -> riverTouchGestureV1EdgeBottom
      TouchLeft -> riverTouchGestureV1EdgeLeft
      TouchRight -> riverTouchGestureV1EdgeRight
    away e = case e of
      TouchUp -> TouchDown
      TouchDown -> TouchUp
      TouchLeft -> TouchRight
      TouchRight -> TouchLeft

onSeat :: ObjectId -> RiverSeatV1Event -> X ()
onSeat s e = case e of
  RiverSeatV1Removed -> do
    si <- gets (M.lookup s . seats)
    ka <- gets keyActions
    withConn $ \c -> do
      forM_ si $ \i -> do
        forM_ (siBindings i) $ \b ->
          if M.member b ka then riverXkbBindingV1Destroy c b else riverPointerBindingV1Destroy c b
        forM_ (siLayerSeat i) (riverLayerShellSeatV1Destroy c)
        forM_ (siGestures i) (riverTouchGestureV1Destroy c . fst)
        forM_ (siTouchSeat i) (riverTouchGesturesSeatV1Destroy c)
      riverSeatV1Destroy c s
    let bs = maybe S.empty (S.fromList . siBindings) si
        gset = maybe S.empty (S.fromList . map fst . siGestures) si
    modify $ \st -> st
      { drag = if fmap dragSeat (drag st) == Just s then Nothing else drag st
      , seats = M.delete s (seats st)
      , keyActions = M.withoutKeys (keyActions st) bs
      , pointerActions = M.withoutKeys (pointerActions st) bs
      , touchActions = M.withoutKeys (touchActions st) gset }
  RiverSeatV1PointerEnter w -> do
    upd (\i -> i { siPointerWindow = Just w })
    ffm <- asks (focusFollowsMouse . config)
    when ffm $ queue' $ do
      -- Only follow the pointer if it really moved: windows sliding under a
      -- still pointer (after a layout change) must not steal the focus.
      -- No reference position yet (startup, restart) means no real movement.
      moved <- gets (maybe False (\i -> isJust (siPosAtLayout i) && siPointerPos i /= siPosAtLayout i)
                       . M.lookup s . seats)
      dragging <- gets (isJust . drag)
      when (moved && not dragging) (reclaim >> focus w)
  RiverSeatV1PointerLeave -> upd (\i -> i { siPointerWindow = Nothing })
  RiverSeatV1WindowInteraction w -> queue' (reclaim >> focus w)
  RiverSeatV1PointerPosition x y -> upd (\i -> i { siPointerPos = Just (fi x, fi y) })
  RiverSeatV1OpDelta dx dy -> onDragSeat (updateDrag (fi dx, fi dy))
  RiverSeatV1OpRelease -> queue' (onDragSeat endDrag)
  _ -> pure ()
  where
    onDragSeat action = do
      active <- gets (fmap dragSeat . drag)
      when (active == Just s) action
    upd f = modify $ \st -> st { seats = M.adjust f s (seats st) }
    -- A window that is pointed at or clicked gets the keyboard even when it
    -- is the one we already hold as focused: river may have given the
    -- keyboard to something else since (a panel with non-exclusive focus),
    -- and asking again for what a window already has costs nothing.
    reclaim = upd (\i -> i { siFocused = Nothing })

------------------------------------------------------------------------------
-- Manage sequence

-- River has one render list across all outputs. Cache the bottom-to-top
-- sequence only for this session, since node IDs belong to the connection.
newtype StackingOrder = StackingOrder [ObjectId]

instance ExtensionClass StackingOrder where
  initialValue = StackingOrder []

-- | Whatever happens while reacting, the sequence is always finished: an
-- unfinished sequence would freeze the whole session.
onManageStart :: X ()
onManageStart = do
  catchX manageBody (XS.put (StackingOrder []))
  g <- asks globals
  withConn (\c -> riverWindowManagerV1ManageFinish c (gWm g))
  catchX publishState (pure ())
  r <- gets restarting
  when r $ do
    saveRestartState
    withConn (\c -> riverWindowManagerV1Stop c (gWm g))

manageBody :: X ()
manageBody = do
  dirty <- gets outputsDirty
  when dirty reconcileOutputs
  enableSeats
  st <- gets started
  unless st $ do
    modify $ \s -> s { started = True }
    setupKeymap
    hook <- asks (startupHook . config)
    void (userCode hook)
  new <- gets (reverse . newWindows)
  modify $ \s -> s { newWindows = [] }
  mapM_ manageWindow new
  reorderRestored
  runPending
  checkLogout
  -- the window with the focus has the attention it wanted
  modify $ \s -> s { urgent = maybe id S.delete (W.peek (windowset s)) (urgent s) }
  lh <- asks (logHook . config)
  void (userCode lh)
  applyManage

runPending :: X ()
runPending = do
  ps <- gets (reverse . pending)
  modify $ \s -> s { pending = [] }
  unless (null ps) $ do
    mapM_ userCode ps
    runPending

enableSeats :: X ()
enableSeats = do
  ss <- gets seats
  ka <- gets keyActions
  c <- asks conn
  cur <- asks (xcursorTheme . config)
  v <- asks (gWmVersion . globals)
  forM_ (M.toList ss) $ \(s, si) -> unless (siEnabled si) $ do
    io $ forM_ (siBindings si) $ \b ->
      if M.member b ka then riverXkbBindingV1Enable c b else riverPointerBindingV1Enable c b
    io $ forM_ (siGestures si) $ \(o, tg) -> configureGesture c o tg >> riverTouchGestureV1Enable c o
    when (v >= 2) $ forM_ cur $ \(name, size) ->
      io (riverSeatV1SetXcursorTheme c s (BC.pack name) (fi size))
  modify $ \st -> st { seats = M.map (\si -> si { siEnabled = True }) (seats st) }

-- | Run a new window through the restart state or the manage hook.
manageWindow :: Window -> X ()
manageWindow w = do
  minfo <- gets (M.lookup w . windowInfo)
  forM_ minfo $ \info -> do
    c <- asks conn
    -- No title bars: ask for server side decorations (we only draw borders)
    -- unless the client cannot live without its own.
    let ssd = wiDecoration info /= 0
    io $ do
      if ssd then riverWindowV1UseSsd c w else riverWindowV1UseCsd c w
      riverWindowV1SetCapabilities c w riverWindowV1CapabilitiesFullscreen
    modifyInfo w (\i -> i { wiManaged = True, wiDecoSent = Just ssd })
    -- river-fx: an opacity of its own, if a rule gives it one
    rules <- asks (maybe [] fxOpacityRules . effects . config)
    matched <- filterM (\(q, _) -> userCodeDef False (runQuery q w)) rules
    forM_ (take 1 matched) $ \(_, o) -> modifyInfo w (\i -> i { wiOpacity = Just o })
    restore <- gets (M.lookup (wiIdentifier info) . restoreState)
    case restore of
      Just (t, mr) -> do
        modify $ \s -> s { restoreState = M.delete (wiIdentifier info) (restoreState s) }
        windows $ \ws ->
          let ws0 = W.insertUp w ws
              -- Workspaces created at runtime (e.g. the scratchpad one) come back too.
              ws' = if W.tagMember t ws0 then ws0
                    else ws0 { W.hidden = W.hidden ws0 ++ [W.Workspace t (W.layout (W.workspace (W.current ws0))) Nothing] }
              ws'' = W.shiftWin t w ws'
          in maybe ws'' (\(a, b, cc, d) -> W.float w (W.RationalRect a b cc d) ws'') mr
      Nothing -> do
        let (mw, mh) = wiMinSize info
            (xw, xh) = wiMaxSize info
            fixed = xw > 0 && xh > 0 && mw == xw && mh == xh
            shouldFloat = isJust (wiParent info) || fixed
        when shouldFloat $
          modify $ \s -> s { needsCenter = S.insert w (needsCenter s) }
        let f | shouldFloat = W.float w (W.RationalRect (1 / 4) (1 / 4) (1 / 2) (1 / 2)) . W.insertUp w
              | otherwise = W.insertUp w
        mh' <- asks (manageHook . config)
        g <- appEndo <$> userCodeDef (Endo id) (runQuery mh' w)
        windows (g . f)

-- | After a restart, windows come back in river's order; put each workspace
-- back in the saved order with the saved focus. Unknown windows go last.
reorderRestored :: X ()
reorderRestored = do
  order <- gets restoreOrder
  unless (M.null order) $ do
    infos <- gets windowInfo
    let key w = M.lookup w infos >>= \i -> M.lookup (wiIdentifier i) order
        fix wsp = case W.stack wsp of
          Nothing -> wsp
          Just st ->
            let sorted = sortOn (\w -> maybe (maxBound :: Int) fst (key w)) (W.integrate st)
                foc = case [ w | w <- sorted, Just (_, True) <- [key w] ] of
                  (f : _) -> f
                  [] -> W.focus st
                (before, after) = break (== foc) sorted
            in wsp { W.stack = Just (W.Stack foc (reverse before) (drop 1 after)) }
    windows (W.mapWorkspace fix)
    pendingRestore <- gets restoreState
    when (M.null pendingRestore) $ modify $ \s -> s { restoreOrder = M.empty }

-- | Push the window set to the compositor. Must run inside a manage sequence.
applyManage :: X ()
applyManage = do
  have <- gets haveScreens
  anim <- asks (animations . config)
  -- Sample once so movement and opacity agree across windows and outputs.
  frame <- traverse (\ac -> (ac,) <$> io getMonotonicTime) anim
  -- Layout modifiers (e.g. noBorders) set these again while laying out.
  modify $ \s -> s { borderWidths = M.empty, tabBars = M.empty }
  when (not have) (syncPreview Nothing)
  when have $ do
    c <- asks conn
    cfg <- asks config
    ws <- gets windowset
    fs <- gets fullscreen
    centre <- gets needsCenter
    preview <- gets $ \st -> do
      d <- drag st
      tag <- case dragKind d of
        DragSwap name -> Just name
        DragInsert name -> Just name
        _ -> Nothing
      if W.currentTag ws == tag && W.peek ws == Just (dragWindow d)
        then Just d else Nothing
    marker <- gets $ \st -> do
      d <- preview
      DragInsert _ <- pure (dragKind d)
      tileDrop st d
    let flt = W.floating ws
        focused = W.peek ws
        normalC = parseColor (normalBorderColor cfg)
        focusC = parseColor (focusedBorderColor cfg)

        place enter sd w r tiled = do
          minfo <- gets (M.lookup w . windowInfo)
          override <- gets (M.lookup w . borderWidths)
          let bw = fromMaybe (borderWidth cfg) override
          forM_ minfo $ \i -> do
            let fsOut = if S.member w fs then Just (sdOutput sd) else Nothing
                -- Translate the preview only. wiGeom remains the layout slot.
                Rectangle x y rw rh = r
                (rx, ry) = case preview of
                  Just d | tiled && dragWindow d == w ->
                    let (dx, dy) = dragDelta d
                    in (rect_x (dragStart d) + dx, rect_y (dragStart d) + dy)
                  _ -> (x, y)
                cw = max 1 (rw - 2 * bw)
                ch = max 1 (rh - 2 * bw)
                -- New floats pick their own size; they get centred at render time.
                size = if S.member w centre && not tiled then (0, 0) else (cw, ch)
                edges = if tiled then 15 else 0
            i' <- case fsOut of
              Just o -> do
                when (wiFullscreen i /= Just o) $ io $ do
                  riverWindowV1Fullscreen c w o
                  riverWindowV1InformFullscreen c w
                pure i { wiFullscreen = Just o }
              Nothing -> do
                let wasFs = isJust (wiFullscreen i)
                when wasFs $ io $ do
                  riverWindowV1ExitFullscreen c w
                  riverWindowV1InformNotFullscreen c w
                let prev = if wasFs then Nothing else wiProposed i
                when (prev /= Just size) $
                  io (riverWindowV1ProposeDimensions c w (fi (fst size)) (fi (snd size)))
                when (wiTiled i /= Just edges) $
                  io (riverWindowV1SetTiled c w (fi edges))
                unless (S.member w centre && not tiled) $ do
                  shown <- gets (M.lookup w . shownPos)
                  p@(px, py) <- animatedPos frame enter w shown (rx + bw, ry + bw)
                  -- exit_fullscreen invalidates the position even if it did not move.
                  when (wasFs || shown /= Just p) $
                    io (riverNodeV1SetPosition c (wiNode i) (fi px) (fi py))
                pure i { wiFullscreen = Nothing, wiProposed = Just size, wiTiled = Just edges }
            let color = if Just w == focused then focusC else normalC
                width = max 0 bw
                borders = (width, color)
            when (wiBordersSent i /= Just borders) $ do
              let (r', g', b', a') = color
              io $ riverWindowV1SetBorders c w (if width > 0 then 15 else 0) (fi width) r' g' b' a'
            when (wiHidden i) $ io (riverWindowV1Show c w)
            -- Animation changes shownPos, often without changing the layout target.
            let geom = if isJust fsOut then wiGeom i else Just r
            when (wiHidden i || wiBordersSent i /= Just borders || wiGeom i /= geom
                  || wiFullscreen i /= wiFullscreen i' || wiProposed i /= wiProposed i'
                  || wiTiled i /= wiTiled i') $
              modifyInfo w (const i' { wiHidden = False, wiBordersSent = Just borders, wiGeom = geom })
            sendFx frame w

    -- Workspaces that changed on a screen slide: the new one in from the
    -- side its name is on in the list, the old one out the other way.
    canFade <- asks (isJust . gFx . globals)
    prevTags <- gets shownTags
    tags <- userWorkspaces
    let slideOf scr = do
          ac <- anim
          pt <- M.lookup (sdOutput (W.screenDetail scr)) prevTags
          let t = W.tag (W.workspace scr)
          if pt == t || not (animWorkspaces ac) then Nothing else pure ()
          i <- elemIndex pt tags
          j <- elemIndex t tags
          if i /= j
            then Just (pt, (if j > i then 1 else -1) * rect_width (sdRect (W.screenDetail scr)))
            else Nothing
        -- window -> (how far it goes, the screen it leaves)
        leaving = M.fromList
          [ (w, ((negate dx, 0), sdRect (W.screenDetail scr)))
          | scr <- W.screens ws, Just (pt, dx) <- [slideOf scr]
          , wsp <- W.hidden ws, W.tag wsp == pt, w <- W.integrate' (W.stack wsp) ]
    modify $ \s -> s { shownTags = M.fromList [ (sdOutput (W.screenDetail scr), W.tag (W.workspace scr)) | scr <- W.screens ws ] }

    placements <- mapM (\scr -> do
      let sd = W.screenDetail scr
          wsp = W.workspace scr
          enter = case (slideOf scr, anim) of
            (Just (_, dx), _) -> Just ((dx, 0), Just (sdRect sd))
            -- a window that appears: it rises into place, or just fades in
            (Nothing, Just ac) | animOpen ac > 0 || (animFade ac && canFade) -> Just ((0, animOpen ac), Nothing)
            _ -> Nothing
          allW = W.integrate' (W.stack wsp)
          -- No floating windows: reuse the original zipper, including its focus.
          floats | M.null flt = []
                 | otherwise = [ (w, fromRationalRect (sdRect sd) rr) | w <- allW, Just rr <- [M.lookup w flt] ]
          tiledWs | M.null flt = wsp
                  | otherwise = wsp { W.stack = W.stack wsp >>= W.filter (`M.notMember` flt) }
      (tiled, ml') <- userCodeDef ([], Nothing) (runLayout tiledWs (sdRect sd))
      forM_ ml' $ \l' -> setLayoutOf (W.tag wsp) l'
      let
          -- Tiled windows the layout chose not to show (e.g. under Full) are hidden.
          shownTiled = S.fromList (map fst tiled)
      forM_ tiled $ \(w, r) -> place enter sd w r True
      forM_ floats $ \(w, r) -> place enter sd w r False
      -- Stacking: tiled, floats (focused float last), fullscreen on top.
      let tiles = map fst tiled
          raised = case preview of
            Just d | dragWindow d `elem` tiles -> filter (/= dragWindow d) tiles ++ [dragWindow d]
            _ -> tiles
          order = raised
                  ++ filter (/= fromMaybe nullObject focused) (map fst floats)
                  ++ [ f | Just f <- [focused], f `elem` map fst floats ]
          order' | S.null fs = order
                 | otherwise = filter (`S.notMember` fs) order ++ filter (`S.member` fs) order
      infos <- gets windowInfo
      let nodes = [ wiNode i | w <- order', Just i <- [M.lookup w infos] ]
          visible w = M.member w flt || S.member w shownTiled
          hiddenHere = filter (not . visible) allW
      mapM_ (hideWindow c) hiddenHere
      mapM_ forgetPos hiddenHere
      pure (if null hiddenHere then allW else filter visible allW, nodes)) (W.screens ws)

    let visibleWins = concatMap fst placements
        order = concatMap snd placements
    StackingOrder previous <- XS.get
    when (order /= previous) $ do
      io $ mapM_ (riverNodeV1PlaceTop c) order
      XS.put (StackingOrder order)

    -- Windows on hidden workspaces.
    let visSet = S.fromList visibleWins
    modify $ \s -> s { shownWindows = visSet }
    forM_ (concatMap (W.integrate' . W.stack) (W.hidden ws)) $ \w ->
      unless (S.member w visSet) $ do
        -- a window of a workspace that is sliding out stays until it is gone
        still <- slideOut frame (M.lookup w leaving) w
        unless still $ hideWindow c w >> forgetPos w

    catchX (syncPreview (fmap (\move -> (move, focusC)) marker)) (pure ())

    -- Layer surfaces that don't pick an output (notifications, launchers,
    -- bars started without one) open on the focused screen.
    let curOut = sdOutput (W.screenDetail (W.current ws))
    lso <- gets (\st -> M.lookup curOut (outputs st) >>= oiLayerShell)
    prevDefault <- gets layerDefault
    forM_ lso $ \l -> when (prevDefault /= Just curOut) $ do
      io (riverLayerShellOutputV1SetDefault c l)
      modify $ \st -> st { layerDefault = Just curOut }

    -- Keyboard focus.
    ss <- gets seats
    forM_ (M.toList ss) $ \(s, si) ->
      unless (siLayerFocus si || siFocused si == Just focused) $ do
        io $ maybe (riverSeatV1ClearFocus c s) (riverSeatV1FocusWindow c s) focused
        modify $ \st -> st { seats = M.adjust (\x -> x { siFocused = Just focused }) s (seats st) }

  forM_ frame expireAnimations
  -- Remember where the pointer was when this layout was applied.
  modifySeats (\si -> si { siPosAtLayout = siPointerPos si })
  updatePresentation
  catchX syncShadows (pure ())
  catchX (syncTabs >> drawTabs) (pure ())

-- | Tearing: an output presents asynchronously (no vsync) only while a
-- window that asked for it is fullscreen on it and shown; everything else
-- is vsync. Rendering state, so valid in manage and render sequences.
updatePresentation :: X ()
updatePresentation = do
  allowed <- asks (allowTearing . config)
  v <- asks (gWmVersion . globals)
  when (v >= 4) $ do
    c <- asks conn
    ws <- gets windowset
    infos <- gets windowInfo
    have <- gets haveScreens
    let shown = S.fromList [ w | have, scr <- W.screens ws, w <- W.integrate' (W.stack (W.workspace scr)) ]
        wantsAsync o = allowed && or
          [ True | (w, i) <- M.toList infos, S.member w shown, wiAsync i, wiFullscreen i == Just o ]
    outs <- gets outputs
    forM_ (M.toList outs) $ \(o, oi) -> do
      let want = wantsAsync o
      when (want /= oiAsync oi) $ do
        io $ riverOutputV1SetPresentationMode c o
          (if want then riverOutputV1PresentationModeAsync else riverOutputV1PresentationModeVsync)
        modify $ \st -> st { outputs = M.adjust (\x -> x { oiAsync = want }) o (outputs st) }

------------------------------------------------------------------------------
-- Animations

type AnimationFrame = (AnimationConfig, Double)

-- | Where to draw a window now, given where it belongs. A window that was
-- drawn somewhere else slides from there; one that is new on the screen
-- comes from @enter@ (an offset, and the screen to stay inside) if given.
-- Called on every manage sequence, so a moving window advances with time.
animatedPos :: Maybe AnimationFrame -> Maybe ((Int, Int), Maybe Rectangle) -> Window -> Maybe (Int, Int) -> (Int, Int) -> X (Int, Int)
animatedPos frame enter w shown target = do
  dragging <- gets (maybe False ((== w) . dragWindow) . drag)
  case frame of
    Just (ac, now) | not dragging -> do
      ma <- gets (M.lookup w . anims)
      fades <- asks (isJust . gFx . globals)
      let fade = if animFade ac && fades then 1 else 0
          moving from clip = if from == target then Nothing else Just (Anim from target now False False clip 0)
          -- a window new on the screen fades in, even if it does not move
          entering from clip
            | from == target && fade == 0 = Nothing
            | otherwise = Just (Anim from target now False False clip fade)
          continuing = maybe False (\a -> anTo a == target && not (anLeaving a)) ma
          a' = case ma of
            Just a | continuing -> Just a
            -- it was going somewhere else (or leaving): turn round from where it is
            Just a -> moving (animAt ac now a) (anClip a)
            Nothing -> case (shown, enter) of
              (Just p, _) -> moving p Nothing
              (Nothing, Just ((dx, dy), clip)) -> entering (fst target + dx, snd target + dy) clip
              (Nothing, Nothing) -> Nothing
      case a' of
        Just a | animProgress ac now a < 1 -> do
          let p = animAt ac now a
          recordFrame w continuing a shown p
          unless (continuing && shown == Just p) $
            clipTo (anClip a) w p
          pure p
        _ -> arrived ma
    -- no animations, or the window follows the pointer: no lag
    _ -> do
      ma <- gets (M.lookup w . anims)
      arrived ma
  where
    arrived ma = do
      forM_ (ma >>= anClip) $ \_ -> unclip w
      when (isJust ma) $ modify $ \s -> s { anims = M.delete w (anims s) }
      rememberPos w shown target
      pure target

-- A running animation keeps the same endpoints and start time across frames.
recordFrame :: Window -> Bool -> Anim -> Maybe (Int, Int) -> (Int, Int) -> X ()
recordFrame w continuing a shown p = do
  unless continuing $ modify $ \s -> s { anims = M.insert w a (anims s) }
  rememberPos w shown p

rememberPos :: Window -> Maybe (Int, Int) -> (Int, Int) -> X ()
rememberPos w shown p = when (shown /= Just p) $
  modify $ \s -> s { shownPos = M.insert w p (shownPos s) }

-- | A window on a workspace that is no longer shown: if its workspace is
-- sliding out (@Just@ how far and off which screen), move it one more step
-- and say it is still on its way; False once it is gone (or does not slide).
slideOut :: Maybe AnimationFrame -> Maybe ((Int, Int), Rectangle) -> Window -> X Bool
slideOut Nothing _ _ = pure False
slideOut frame@(Just (ac, now)) start w = do
  ma <- gets (M.lookup w . anims)
  shown <- gets (M.lookup w . shownPos)
  minfo <- gets (M.lookup w . windowInfo)
  let continuing = maybe False anLeaving ma
      a' = case (ma, start, shown) of
        (Just a, _, _) | continuing -> Just a
        -- it starts leaving from where it is drawn now
        (_, Just ((dx, dy), clip), Just (x, y)) ->
          Just (Anim (x, y) (x + dx, y + dy) now False True (Just clip) (if animFade ac then -1 else 0))
        _ -> Nothing
  case (a', minfo) of
    (Just a, Just i) | animProgress ac now a < 1 -> do
      let p = animAt ac now a
      -- A continuing slide retains its clip rectangle. Opacity can
      -- still change when rounding produces the same pixel twice.
      unless (continuing && shown == Just p) $ do
        c <- asks conn
        io (riverNodeV1SetPosition c (wiNode i) (fi (fst p)) (fi (snd p)))
        clipTo (anClip a) w p
      recordFrame w continuing a shown p
      sendFx frame w
      pure True
    _ -> pure False

orElse :: Maybe a -> Maybe a -> Maybe a
orElse (Just a) _ = Just a
orElse Nothing b = b

-- | The colour of a glow is not part of what 'sendFx' compares: after the
-- effects changed, send them all again.
forgetFxSent :: X ()
forgetFxSent = modify $ \s -> s { windowInfo = M.map (\i -> i { wiFxSent = Nothing }) (windowInfo s) }

-- | Tell river-fx how to draw a window, if it changed: its opacity (the
-- configured one, times how far a fade has got), its corner radius and the
-- blur behind it. Nothing on plain river.
sendFx :: Maybe AnimationFrame -> Window -> X ()
sendFx frame w = do
  fx <- asks (gFx . globals)
  cfg <- asks config
  forM_ fx $ \fxo -> do
    focused <- gets (W.peek . windowset)
    isFs <- gets (S.member w . fullscreen)
    ma <- gets (M.lookup w . anims)
    own <- gets (\s -> M.lookup w (windowInfo s) >>= wiOpacity)
    live <- gets liveFx
    let (ec, shadowCfg) = effectiveEffects live cfg
        byFocus = maybe 1 (\e -> if Just w == focused then fxActiveOpacity e else fxInactiveOpacity e) ec
        factor = case (ma, frame) of
          (Just a, Just (ac, now)) | anFade a /= 0 ->
            let eased = 1 - (1 - animProgress ac now a) ^ (3 :: Int)
            in if anFade a > 0 then eased else 1 - eased
          _ -> 1
        -- a fullscreen window is opaque: nothing shows behind it anyway
        op = if isFs then 1 else max 0 (min 1 (fromMaybe byFocus own * factor))
        word x = round (max 0 (min 1 x) * 4294967295) :: Word32
    gl <- asks globals
    let v2 = gFxVersion gl >= 2
    hasShadow <- if v2 then maybe (pure False) (`shadowWanted` w) shadowCfg else pure False
    let glow = ec >>= fxFocusedShadowColor
        shadow = if hasShadow then Just (Just w == focused && isJust glow) else Nothing
        dim = if isFs || Just w == focused then 0 else maybe 0 fxInactiveDim ec
        want0 = (word op, maybe 0 (max 0 . fxCornerRadius) ec, maybe 0 (word . fxBlur) ec, shadow)
        want = let (a, b, c', d) = want0 in (a, b, c', d, word dim)
    sent <- gets (\s -> M.lookup w (windowInfo s) >>= wiFxSent)
    when (sent /= Just want) $ do
      c <- asks conn
      let (o, r, b, sh, dm) = want
          (so, sr, sb, ssh, sdm) = fromMaybe (maxBound, 0, 0, Nothing, 0) sent
          v5 = gFxVersion gl >= 5
          new = sent == Nothing
      io $ do
        when (o /= so || new) (riverFxV1SetOpacity c fxo w o)
        when (r /= sr || new) (riverFxV1SetCornerRadius c fxo w (fi r))
        when (b /= sb || new) (riverFxV1SetBlur c fxo w b)
        when (v5 && dm /= sdm) (riverFxV1SetDim c fxo w dm)
        when (sh /= ssh) $ case (shadowCfg, sh) of
          (Just sc0, Just lit) -> do
            -- premultiplied, like border colours
            let sc = if lit then sc0 { shadowColor = fromMaybe (shadowColor sc0) glow } else sc0
                (cr, cg, cb) = shadowRgb sc
                a = max 0 (min 1 (shadowOpacity sc))
                (dx, dy) = shadowOffset sc
            riverFxV1SetShadow c fxo w (fi (max 0 (shadowRadius sc))) (fi dx) (fi dy)
              (word (cr * a)) (word (cg * a)) (word (cb * a)) (word a)
          _ -> riverFxV1SetShadow c fxo w 0 0 0 0 0 0 0
        -- a window that closes fades out: river-fx does it, the window is
        -- out of our hands by then
        when (new && v2) $ case animations cfg of
          Just ac | animFade ac -> do
            riverFxV1SetCloseFade c fxo w (fi (max 0 (animDuration ac)))
            when (v5 && animCloseScale ac < 1) $
              riverFxV1SetCloseScale c fxo w (word (animCloseScale ac))
          _ -> pure ()
        when (new && v5) $ case animations cfg of
          Just ac | animResizeFade ac -> riverFxV1SetResizeFade c fxo w (fi (max 0 (animDuration ac)))
          _ -> pure ()
      modifyInfo w (\i -> i { wiFxSent = Just want })

-- | A window sliding out is still shown by river even after it leaves
-- shownWindows. Track hide/show on the window itself until the slide ends.
hideWindow :: Conn -> Window -> X ()
hideWindow c w = do
  info <- gets (M.lookup w . windowInfo)
  forM_ info $ \i -> unless (wiHidden i) $ do
    io (riverWindowV1Hide c w)
    modifyInfo w (\x -> x { wiHidden = True })

-- | A window that is hidden now: it has no position to slide from later.
forgetPos :: Window -> X ()
forgetPos w = do
  had <- gets (M.lookup w . anims)
  forM_ (had >>= anClip) $ \_ -> unclip w
  modify $ \s -> s { anims = M.delete w (anims s), shownPos = M.delete w (shownPos s) }

-- | 0 at the start of a movement, 1 when it has arrived.
animProgress :: AnimationConfig -> Double -> Anim -> Double
animProgress ac now a
  | animDuration ac <= 0 = 1
  | not (anStarted a) = 0
  | otherwise = max 0 (min 1 ((now - anStart a) * 1000 / fromIntegral (animDuration ac)))

-- | Where a moving window is now: fast at first, settling at the end.
animAt :: AnimationConfig -> Double -> Anim -> (Int, Int)
animAt ac now a = (go (fst (anFrom a)) (fst (anTo a)), go (snd (anFrom a)) (snd (anTo a)))
  where
    t = animProgress ac now a
    e | isJust (anClip a) = t * t * (3 - 2 * t)
      | otherwise = 1 - (1 - t) ^ (3 :: Int)
    go from to = from + round (fromIntegral (to - from) * e :: Double)

-- | Keep a sliding window inside its screen, so it does not show on the
-- monitor next to it. The clip box is relative to the window.
clipTo :: Maybe Rectangle -> Window -> (Int, Int) -> X ()
clipTo Nothing _ _ = pure ()
clipTo (Just (Rectangle sx sy sw sh)) w (px, py) = do
  v <- asks (gWmVersion . globals)
  c <- asks conn
  when (v >= 2) $ io (riverWindowV1SetClipBox c w (fi (sx - px)) (fi (sy - py)) (fi sw) (fi sh))

unclip :: Window -> X ()
unclip w = do
  v <- asks (gWmVersion . globals)
  c <- asks conn
  alive <- gets (M.member w . windowInfo)
  when (v >= 2 && alive) $ io (riverWindowV1SetClipBox c w 0 0 0 0)

-- | One sleeping worker per animated session. No periodic wakeups while idle.
newtype FrameTimer = FrameTimer (Maybe (MVar Int))

instance ExtensionClass FrameTimer where
  initialValue = FrameTimer Nothing

withFrameTimer :: X a -> X a
withFrameTimer action = do
  conf <- ask
  case animations (config conf) of
    Nothing -> action
    Just _ -> do
      st <- get
      requests <- io newEmptyMVar
      let worker = frameLoop (inputs conf) requests Nothing
      (result, st') <- io $ E.bracket (forkIO worker) killThread $ \_ ->
        runX conf st (XS.put (FrameTimer (Just requests)) >> action)
      put st'
      XS.put (FrameTimer Nothing)
      pure result

-- Keep the phase across requests, without ticking while idle or replaying missed frames.
frameLoop :: Chan Input -> MVar Int -> Maybe (Int, Double) -> IO ()
frameLoop ch requests previous = do
  fps <- takeMVar requests
  now <- getMonotonicTime
  let period = 1 / fromIntegral fps
      target = case previous of
        Just (rate, deadline) | rate == fps && now >= deadline && now < deadline + period ->
          deadline + period
        _ -> now + period
  frameTick ch (max 1 (ceiling ((target - now) * 1000000)))
  frameLoop ch requests (Just (fps, target))

frameTick :: Chan Input -> Int -> IO ()
frameTick ch delay = do
  threadDelay delay
  writeChan ch (InRun (modify (\s -> s { animTick = False })))

-- | While something is moving, ask for another manage sequence one frame
-- from now; movements nobody advanced for a while (a window that went
-- fullscreen, say) are dropped so the frames stop.
expireAnimations :: AnimationFrame -> X ()
expireAnimations (ac, now) = do
  let collect w a rest
        | (now - anStart a) * 1000 > fromIntegral (animDuration ac) + 500 = w : rest
        | otherwise = rest
  stale <- gets (M.foldrWithKey collect [] . anims)
  mapM_ (\w -> gets (M.lookup w . anims) >>= \a -> forM_ (a >>= anClip) (const (unclip w))) stale
  unless (null stale) $ modify $ \s -> s { anims = foldr M.delete (anims s) stale }

-- River always follows manage with render. Start the wait here so a slow
-- client resize cannot queue an extra tick before the first frame starts.
scheduleAnimationFrame :: AnimationConfig -> X ()
scheduleAnimationFrame ac = do
  active <- gets (not . M.null . anims)
  scheduled <- gets animTick
  when (active && not scheduled) $ do
    modify $ \s -> s { animTick = True }
    let fps = max 1 (min 1000000 (animFps ac))
    FrameTimer timer <- XS.get
    case timer of
      Just requests -> void $ io $ tryPutMVar requests fps
      Nothing -> do
        -- Standalone users of handleEvent may not run the session wrapper.
        ch <- asks inputs
        void $ io $ forkIO (frameTick ch (1000000 `div` fps))

------------------------------------------------------------------------------
-- Render sequence

onRenderStart :: X ()
onRenderStart = do
  catchX renderBody (pure ())
  catchX drawShadows (pure ())
  catchX drawTabs (pure ())
  g <- asks globals
  withConn (\c -> riverWindowManagerV1RenderFinish c (gWm g))

renderBody :: X ()
renderBody = do
  -- A movement starts when its first frame is drawn, which is now: river
  -- may have waited for windows to redraw since the manage sequence that
  -- created it, and that wait must not eat the beginning.
  pendingStart <- gets (any (not . anStarted) . anims)
  when pendingStart $ do
    now <- io getMonotonicTime
    modify $ \s -> s { anims = M.map (\a -> if anStarted a then a else a { anStart = now, anStarted = True }) (anims s) }
  animation <- asks (animations . config)
  forM_ animation scheduleAnimationFrame
  -- A presentation hint arrives right before a render sequence.
  updatePresentation
  c <- asks conn
  bw <- asks (borderWidth . config)
  centre <- gets needsCenter
  atCaret <- gets atTextCursor
  caret <- gets textCursor
  infos <- gets windowInfo
  ws <- gets windowset
  forM_ (S.toList centre) $ \w -> case M.lookup w infos of
    Just i | Just (dw, dh) <- wiDims i, M.member w (W.floating ws) -> do
      let Rectangle sx sy sw sh = sdRect (screenOfWindow w ws)
          -- A window that picked a size bigger than the screen (a GTK file
          -- chooser on a small or scaled output) is shrunk to fit.
          fw = min sw (dw + 2 * bw)
          fh = min sh (dh + 2 * bw)
          (x, y) = case caret of
            -- next to the text cursor: under it, or over it if there is
            -- no room below, and never off the screen
            Just (Rectangle cx cy _ ch) | S.member w atCaret ->
              let gap = 4
                  below = cy + ch + gap
              in ( max sx (min cx (sx + sw - fw))
                 , if below + fh <= sy + sh then below else max sy (cy - gap - fh) )
            _ -> (sx + (sw - fw) `div` 2, sy + (sh - fh) `div` 2)
          fits = fw == dw + 2 * bw && fh == dh + 2 * bw
      setFloatGeometry w (Rectangle x y fw fh)
      io (riverNodeV1SetPosition c (wiNode i) (fi (x + bw)) (fi (y + bw)))
      modify $ \s -> s { shownPos = M.insert w (x + bw, y + bw) (shownPos s), anims = M.delete w (anims s) }
      modify $ \s -> s { needsCenter = S.delete w (needsCenter s), atTextCursor = S.delete w (atTextCursor s) }
      -- Its proposal was (0,0). The next manage sequence proposes the size
      -- of the float: nothing to send if the window fits, the shrunk size
      -- (in a manage sequence asked for right now) if it does not.
      modifyInfo w (\i' -> i' { wiProposed = Just (dw, dh) })
      unless fits $ do
        wm <- asks (gWm . globals)
        io (riverWindowManagerV1ManageDirty c wm)
    Just _ | not (M.member w (W.floating ws)) ->
      modify $ \s -> s { needsCenter = S.delete w (needsCenter s) }
    _ -> pure ()

------------------------------------------------------------------------------
-- Colours

-- | Parse "#rrggbb" / "#rrggbbaa" into premultiplied 32-bit RGBA components.
parseColor :: String -> (Word32, Word32, Word32, Word32)
parseColor ('#' : hex)
  | all isHexDigit hex, length hex `elem` [6, 8] =
      let byte i = digitToInt (hex !! i) * 16 + digitToInt (hex !! (i + 1))
          a = if length hex == 8 then byte 6 else 255
          pm v = fromIntegral (v * a `div` 255) * 0x01010101
      in (pm (byte 0), pm (byte 2), pm (byte 4), fromIntegral a * 0x01010101)
parseColor _ = (0xffffffff, 0, 0, 0xffffffff)

------------------------------------------------------------------------------
-- Restart

-- | Ask for a restart at the end of the next manage sequence.
requestRestart :: X ()
requestRestart = do
  modify $ \s -> s { restarting = True }
  g <- asks globals
  withConn (\c -> riverWindowManagerV1ManageDirty c (gWm g))

restartStateFile :: IO FilePath
restartStateFile = do
  dir <- fromMaybe "/tmp" <$> lookupEnv "XDG_RUNTIME_DIR"
  disp <- fromMaybe "wayland-0" <$> lookupEnv "WAYLAND_DISPLAY"
  pure (dir </> ("rivermonad-" ++ map (\ch -> if ch == '/' then '_' else ch) disp ++ ".state"))

type FloatS = Maybe (Rational, Rational, Rational, Rational)

-- | What survives a restart: the current workspace, each window's workspace
-- and floating geometry (by river identifier), every workspace's layout and
-- the persistent extensible state.
type SavedState = (WorkspaceId, [(String, WorkspaceId, FloatS, Int, Bool)], [(WorkspaceId, String)], [(String, String)])

data Restored = Restored
  { rsView    :: Maybe WorkspaceId
  , rsWindows :: M.Map String (WorkspaceId, FloatS)
  , rsOrder   :: M.Map String (Int, Bool)
  , rsLayouts :: [(WorkspaceId, String)]
  , rsExt     :: [(String, String)]
  }

saveRestartState :: X ()
saveRestartState = do
  ws <- gets windowset
  infos <- gets windowInfo
  ext <- gets extensibleState
  let entries =
        [ ( wiIdentifier i, W.tag wsp
          , fmap (\(W.RationalRect a b c d) -> (a, b, c, d)) (M.lookup w (W.floating ws))
          , pos, Just w == fmap W.focus (W.stack wsp) )
        | wsp <- W.workspaces ws
        , (pos, w) <- zip [0 ..] (W.integrate' (W.stack wsp))
        , Just i <- [M.lookup w infos]
        , not (null (wiIdentifier i)) ]
      layouts = [ (W.tag wsp, show (W.layout wsp)) | wsp <- W.workspaces ws ]
      exts = [ (k, v) | (k, e) <- M.toList ext
                      , Just v <- [case e of
                                     Left str -> Just str
                                     Right (PersistentExtension x) -> Just (show x)
                                     Right (StateExtension _) -> Nothing] ]
      saved = (W.currentTag ws, entries, layouts, exts) :: SavedState
  path <- io restartStateFile
  io $ void (E.try (writeFile path (show saved)) :: IO (Either E.IOException ()))

loadRestartState :: IO Restored
loadRestartState = do
  path <- restartStateFile
  r <- E.try (readFile path >>= \s -> length s `seq` pure s) :: IO (Either E.IOException String)
  _ <- E.try (removeFile path) :: IO (Either E.IOException ())
  pure $ case r of
    Right s | [(saved, "")] <- reads s ->
      let (cur, es, ls, xs) = saved :: SavedState
      in Restored (Just cur) (M.fromList [ (ident, (t, mr)) | (ident, t, mr, _, _) <- es ])
                  (M.fromList [ (ident, (p, f)) | (ident, _, _, p, f) <- es ]) ls xs
    _ -> Restored Nothing M.empty M.empty [] []

-- | Re-apply saved layouts (parsed with the configured layout as template;
-- if the configuration changed and they no longer parse, keep the default).
applyRestoredLayouts :: Layout Window -> [(WorkspaceId, String)] -> WindowSet -> WindowSet
applyRestoredLayouts template saved = W.mapWorkspace $ \wsp ->
  case lookup (W.tag wsp) saved >>= parse of
    Just l -> wsp { W.layout = l }
    Nothing -> wsp
  where
    parse str = case readsLayout template str of
      [(l, rest)] | all (== ' ') rest -> Just l
      _ -> Nothing

------------------------------------------------------------------------------
-- IPC

-- | Run an action requested on the IPC socket (inside a manage sequence).
runIPCAction :: IPCAction -> X ()
runIPCAction a = case a of
  IPCFocusWorkspace t -> windows (W.view t)
  IPCGreedyViewWorkspace t -> windows (W.greedyView t)
  IPCNextLayout -> sendMessage NextLayout
  IPCJumpToLayout n -> sendMessage (JumpToLayout n)
  IPCFocusUp -> windows W.focusUp
  IPCFocusDown -> windows W.focusDown
  IPCRestart -> requestRestart
  IPCNextKeyboardLayout -> nextKeyboardLayout
  IPCLogout -> logoutGracefully
  IPCLogoutCheck n -> logoutTimedOut n
  IPCNextWorkspace -> nextWS
  IPCPrevWorkspace -> prevWS
  IPCToggleWorkspace -> toggleWS
  IPCMoveToWorkspace t -> windows (W.shift t)
  IPCClose -> kill
  IPCToggleFloating -> withFocused $ \w -> do
    fl <- gets (M.member w . W.floating . windowset)
    if fl then sinkWindow w else float w
  IPCToggleFullscreen -> toggleFullscreen
  IPCFocusMaster -> windows W.focusMaster
  IPCSwapMaster -> windows W.swapMaster
  IPCShrink -> sendMessage Shrink
  IPCExpand -> sendMessage Expand
  IPCIncMaster n -> sendMessage (IncMasterN n)
  IPCFocusWindow c -> do
    -- the first match after the focused window, in workspace order, so
    -- repeating the request cycles through all of them
    ms <- matchingWindows c
    ws <- gets windowset
    let order = concatMap (W.integrate' . W.stack) (W.workspaces ws)
        after = drop 1 (dropWhile ((/= W.peek ws) . Just) order)
    tags <- userWorkspaces
    case filter (`elem` ms) after ++ filter (`elem` ms) order of
      -- one waiting on a hidden workspace (minimised, a scratchpad) is
      -- brought to this one, instead of showing that workspace
      w : _ | Just t <- W.findTag w ws, t `notElem` tags ->
                windows (\s -> W.focusWindow w (W.shiftWin (W.currentTag s) w s))
            | otherwise -> windows (W.focusWindow w)
      [] -> pure ()
  IPCCloseWindow c -> matchingWindows c >>= mapM_ killWindow
  IPCMoveWindow c t -> matchingWindows c >>= mapM_ (\w -> windows (W.shiftWin t w))
  IPCSpawn cmd -> spawn cmd
  -- what is not said keeps the value it had; every window is drawn again
  -- with the new effects in the render sequence that follows
  IPCSetEffects l -> do
    modify $ \s -> let o = liveFx s in s { liveFx = LiveEffects
      { liveCornerRadius = liveCornerRadius l `orElse` liveCornerRadius o
      , liveInactiveOpacity = liveInactiveOpacity l `orElse` liveInactiveOpacity o
      , liveBlur = liveBlur l `orElse` liveBlur o
      , liveInactiveDim = liveInactiveDim l `orElse` liveInactiveDim o
      , liveGlow = liveGlow l `orElse` liveGlow o
      , liveShadows = liveShadows l `orElse` liveShadows o } }
    forgetFxSent
  IPCResetEffects -> modify (\s -> s { liveFx = noLiveEffects }) >> forgetFxSent
  IPCRun n -> do
    acts <- asks (ipcActions . config)
    case lookup n acts of
      Just act -> act
      Nothing -> io (hPutStrLn stderr ("rivermonad: IPC: no action called " ++ show n))

-- | The managed windows that match every field of the criteria.
matchingWindows :: WindowCriteria -> X [Window]
matchingWindows (WindowCriteria app tit ident) = do
  ws <- gets windowset
  infos <- gets windowInfo
  let ok i = maybe True (== wiAppId i) app
          && maybe True (`isInfixOf` wiTitle i) tit
          && maybe True (== wiIdentifier i) ident
  pure [ w | w <- W.allWindows ws, Just i <- [M.lookup w infos], ok i ]

-- | Publish the state to IPC subscribers (they only get it when it changes).
--
-- @{"State":{"workspaces":[...],"focused_output":...,"title":...,"app_id":...}}@
-- Each workspace: name, idx (1-based, configuration order first), output
-- (connector name or null), focused, visible, windows, layout, urgent (a
-- window of it wants attention), extra (not in the configured workspaces,
-- e.g. the scratchpad one). "windows" lists every window: id, app_id,
-- title, workspace, focused, floating, urgent, hidden (on a workspace
-- outside the configured ones: minimised, a scratchpad).
publishState :: X ()
publishState = do
  ws <- gets windowset
  infos <- gets windowInfo
  urg <- gets urgent
  gl <- asks globals
  cfgNow <- asks config
  live <- gets liveFx
  outs <- gets outputs
  tags <- userWorkspaces
  publish <- asks ipcPublish
  have <- gets haveScreens
  kbl <- currentKeyboardLayout
  let outName sd = M.lookup (sdOutput sd) outs >>= oiName
      shownOn = M.fromList [ (W.tag (W.workspace s), outName (W.screenDetail s)) | have, s <- W.screens ws ]
      extras = [ W.tag w | w <- W.workspaces ws, W.tag w `notElem` tags ]
      ordered = tags ++ extras
      byTag = M.fromList [ (W.tag w, w) | w <- W.workspaces ws ]
      wsJson i t = do
        w <- M.lookup t byTag
        pure $ J.obj
          [ ("name", J.str t)
          , ("idx", J.JNum (fromIntegral (i :: Int)))
          , ("output", maybe J.JNull J.str (M.lookup t shownOn >>= id))
          , ("focused", J.JBool (have && t == W.currentTag ws))
          , ("visible", J.JBool (M.member t shownOn))
          , ("windows", J.JNum (fromIntegral (length (W.integrate' (W.stack w)))))
          , ("layout", J.str (description (W.layout w)))
          , ("urgent", J.JBool (any (`S.member` urg) (W.integrate' (W.stack w))))
          , ("extra", J.JBool (t `notElem` tags)) ]
      focusedInfo = W.peek ws >>= \w -> M.lookup w infos
      -- every window, workspace by workspace in their order, each in its
      -- stack order (for task bars)
      winJsonAll t w = do
        i <- M.lookup w infos
        pure $ J.obj
          [ ("id", J.str (wiIdentifier i))
          , ("app_id", J.str (wiAppId i))
          , ("title", J.str (wiTitle i))
          , ("workspace", J.str t)
          , ("focused", J.JBool (have && W.peek ws == Just w))
          , ("floating", J.JBool (M.member w (W.floating ws)))
          , ("urgent", J.JBool (S.member w urg))
          , ("hidden", J.JBool (t `notElem` tags)) ]
      allWins = [ j | t <- ordered, Just wsp <- [M.lookup t byTag]
                    , w <- W.integrate' (W.stack wsp), Just j <- [winJsonAll t w] ]
      state = J.obj [ ("State", J.obj
        [ ("workspaces", J.JArr [ j | (i, t) <- zip [1 ..] ordered, Just j <- [wsJson i t] ])
        , ("windows", J.JArr allWins)
        , ("focused_output", maybe J.JNull J.str (if have then outName (W.screenDetail (W.current ws)) else Nothing))
        , ("title", maybe J.JNull (J.str . wiTitle) focusedInfo)
        , ("app_id", maybe J.JNull (J.str . wiAppId) focusedInfo)
        , ("keyboard_layout", maybe J.JNull J.str kbl)
        , ("fx", fxJson) ]) ]
      -- river-fx: the version of river-fx-v1 and the effects in force; null
      -- on plain river
      (ecNow, scNow) = effectiveEffects live cfgNow
      fxJson = case gFx gl of
        Nothing -> J.JNull
        Just _ -> J.obj
          [ ("version", J.JNum (fromIntegral (gFxVersion gl)))
          , ("corner_radius", J.JNum (fromIntegral (maybe 0 fxCornerRadius ecNow)))
          , ("inactive_opacity", J.JNum (maybe 1 fxInactiveOpacity ecNow))
          , ("blur", J.JNum (maybe 0 fxBlur ecNow))
          , ("inactive_dim", J.JNum (maybe 0 fxInactiveDim ecNow))
          , ("glow", maybe J.JNull J.str (ecNow >>= fxFocusedShadowColor))
          , ("shadows", J.JBool (isJust scNow)) ]
  io (publish (J.renderUtf8 state))
  -- The reply to the IPC request "Windows": the windows on screen, topmost
  -- first (fullscreen, then floating, then tiled; the focused one first
  -- within each group). x, y, width and height are in the global logical
  -- coordinates grim and slurp use, borders included.
  publishWins <- asks ipcPublishWindows
  let num = J.JNum . fromIntegral
      focusedWin = W.peek ws
      outRect o = do
        oi <- M.lookup o outs
        (x, y) <- oiPos oi
        (w, h) <- oiDims oi
        pure (Rectangle x y w h)
      winJson scr w = do
        i <- M.lookup w infos
        let floating = M.member w (W.floating ws)
            fullscreen = isJust (wiFullscreen i)
        Rectangle x y wd ht <- case wiFullscreen i of
          Just o -> outRect o
          Nothing -> case M.lookup w (W.floating ws) of
            Just rr -> Just (fromRationalRect (sdRect (W.screenDetail scr)) rr)
            Nothing -> wiGeom i
        let rank = (if fullscreen then 0 else if floating then 1 else 2 :: Int, Just w /= focusedWin)
        pure (rank, J.obj
          [ ("id", J.str (wiIdentifier i))
          , ("app_id", J.str (wiAppId i))
          , ("title", J.str (wiTitle i))
          , ("workspace", J.str (W.tag (W.workspace scr)))
          , ("output", maybe J.JNull J.str (outName (W.screenDetail scr)))
          , ("x", num x), ("y", num y), ("width", num wd), ("height", num ht)
          , ("focused", J.JBool (Just w == focusedWin))
          , ("floating", J.JBool floating)
          , ("fullscreen", J.JBool fullscreen) ])
      wins = [ r | have, scr <- W.screens ws, w <- W.integrate' (W.stack (W.workspace scr))
                 , Just r <- [winJson scr w] ]
  io (publishWins (J.renderUtf8 (J.obj [("Windows", J.JArr (map snd (sortOn fst wins)))])))
