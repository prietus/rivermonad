-- | Bars of tabs: river decorations above windows, drawn by rivermonad
-- into wl_shm buffers (see @rivermonad_tabs_fd@ in cbits/rivermonad.c).
-- Layouts ask for them by putting a 'TabBar' in 'tabBars' while they lay
-- out; see "Rivermonad.Layout.Tabbed".
module Rivermonad.Tabs
  ( syncTabs
  , drawTabs
  , dropTabs
  ) where

import Control.Monad (forM_, unless, when)
import qualified Data.ByteString as B
import qualified Data.Map.Strict as M
import Data.Maybe (fromMaybe, listToMaybe)
import qualified Data.Set as S
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Foreign.C.String (CString)
import Foreign.C.Types (CInt (..))
import Foreign.Marshal.Array (withArray)
import Foreign.Ptr (Ptr)
import System.Posix.IO (closeFd)
import System.Posix.Types (Fd (..))

import Rivermonad.Core
import qualified Rivermonad.StackSet as W
import Rivermonad.Wayland.Protocol

foreign import ccall safe "rivermonad_tabs_fd"
  c_tabs_fd :: CInt -> CInt -> CInt -> CInt -> CInt -> CString -> CString -> Ptr CString -> IO CInt

-- | Manage sequence: a decoration for every window a layout wants a bar
-- above (and that is on screen, not fullscreen); the others lose theirs.
syncTabs :: X ()
syncTabs = do
  bars <- gets tabBars
  cur <- gets tabDecos
  g <- asks globals
  fs <- gets fullscreen
  shown <- gets shownWindows
  infos <- gets windowInfo
  let wanted = case (gCompositor g, gShm g) of
        (Just _, Just _) -> M.filterWithKey (\w _ -> S.member w shown && S.notMember w fs && M.member w infos) bars
        _ -> M.empty
  forM_ (M.keys cur) $ \w -> unless (M.member w wanted) (dropTabs w)
  c <- asks conn
  forM_ (gCompositor g) $ \comp ->
    forM_ (M.keys wanted) $ \w -> unless (M.member w cur) $ do
      td <- io $ do
        surf <- wlCompositorCreateSurface c comp
        -- an empty input region: clicks go through the bar
        region <- wlCompositorCreateRegion c comp
        wlSurfaceSetInputRegion c surf region
        wlRegionDestroy c region
        deco <- riverWindowV1GetDecorationAbove c w surf
        pure (TabDeco surf deco Nothing Nothing)
      modify $ \s -> s { tabDecos = M.insert w td (tabDecos s) }

-- | Manage or render sequence: (re)draw the bars whose width, titles or
-- active tab changed.
drawTabs :: X ()
drawTabs = do
  mshm <- asks (gShm . globals)
  bwDefault <- asks (borderWidth . config)
  forM_ mshm $ \shm -> do
    decos <- gets tabDecos
    bars <- gets tabBars
    infos <- gets windowInfo
    overrides <- gets borderWidths
    ws <- gets windowset
    outs <- gets outputs
    c <- asks conn
    forM_ (M.toList decos) $ \(w, td) ->
      forM_ ((,) <$> M.lookup w bars <*> (M.lookup w infos >>= wiDims)) $ \(bar, (cw, _)) -> do
        let bw = max 0 (M.findWithDefault bwDefault w overrides)
            th = tbTheme bar
            width = cw + 2 * bw
            height = max 1 (decoHeight th)
            titles = [ maybe "" label (M.lookup t infos) | t <- tbTabs bar ]
            label i = if null (wiTitle i) then wiAppId i else wiTitle i
            scale = fromMaybe 1 $ listToMaybe
              [ oiScale oi | scr <- W.screens ws, w `elem` W.integrate' (W.stack (W.workspace scr))
                           , Just oi <- [M.lookup (sdOutput (W.screenDetail scr)) outs] ]
            key = (width, bw, scale, titles, tbActive bar, th)
        when (tdDrawn td /= Just key && width > 0 && not (null titles)) $ do
          let colours = [ activeColor th, activeTextColor th, activeBorderColor th
                        , inactiveColor th, inactiveTextColor th, inactiveBorderColor th ]
              packed = B.concat [ utf8z (clean t) | t <- titles ]
          fd <- io $ B.useAsCString packed $ \ctitles ->
                  B.useAsCString (utf8z' (fontName th)) $ \cfont ->
                    withCStrings colours $ \ccols ->
                      c_tabs_fd (fi width) (fi height) (fi scale) (fi (length titles)) (fi (tbActive bar))
                                ctitles cfont ccols
          when (fd >= 0) $ do
            let bufW = width * scale
                bufH = height * scale
            buf <- io $ do
              pool <- wlShmCreatePool c shm (Fd fd) (fi (bufW * bufH * 4))
              b <- wlShmPoolCreateBuffer c pool 0 (fi bufW) (fi bufH) (fi (bufW * 4)) wlShmFormatArgb8888
              wlShmPoolDestroy c pool
              closeFd (Fd fd)
              let surf = tdSurface td
              wlSurfaceSetBufferScale c surf (fi scale)
              wlSurfaceAttach c surf b 0 0
              wlSurfaceDamageBuffer c surf 0 0 (fi bufW) (fi bufH)
              -- right above the window and its top border
              riverDecorationV1SetOffset c (tdDecoration td) (fi (negate bw)) (fi (negate (bw + height)))
              riverDecorationV1SyncNextCommit c (tdDecoration td)
              wlSurfaceCommit c surf
              pure b
            -- the old buffer may still be on screen: free it once released
            forM_ (tdBuffer td) $ \old ->
              modify $ \s -> s { retiredBuffers = S.insert old (retiredBuffers s) }
            modify $ \s -> s { tabDecos = M.insert w td { tdDrawn = Just key, tdBuffer = Just buf } (tabDecos s) }
  where
    fi :: (Integral a, Num b) => a -> b
    fi = fromIntegral
    -- titles are packed NUL-terminated, one after another
    clean = map (\ch -> if ch < ' ' then ' ' else ch)
    utf8z s = TE.encodeUtf8 (T.pack s) <> B.singleton 0
    utf8z' s = TE.encodeUtf8 (T.pack (filter (/= '\0') s))

-- | An array of C strings, alive while the action runs.
withCStrings :: [String] -> (Ptr CString -> IO a) -> IO a
withCStrings strs act = go strs []
  where
    go [] acc = withArray (reverse acc) act
    go (s : rest) acc = B.useAsCString (TE.encodeUtf8 (T.pack (filter (/= '\0') s))) (\p -> go rest (p : acc))

-- | Remove a window's bar (window closed, hidden, another layout...).
dropTabs :: Window -> X ()
dropTabs w = do
  m <- gets (M.lookup w . tabDecos)
  forM_ m $ \td -> do
    c <- asks conn
    io $ do
      riverDecorationV1Destroy c (tdDecoration td)
      wlSurfaceDestroy c (tdSurface td)
      forM_ (tdBuffer td) (wlBufferDestroy c)
    modify $ \s -> s { tabDecos = M.delete w (tabDecos s) }
