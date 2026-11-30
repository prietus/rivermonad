-- | Floating windows that come back where you left them, after
-- @XMonad.Hooks.PositionStoreHooks@.
--
-- > main = rivermonad $ positionStore def { ... }
--
-- A Wayland window cannot say where it wants to be, so rivermonad centres
-- every new floating window. With this, the place and size you give a
-- floating window (dragging it with @M-button1@, resizing it with
-- @M-button3@) are remembered for its application, and the next window of
-- that application that would be centred opens there instead: the
-- calculator in its corner, the file chooser at the size you like.
--
-- Windows are told apart by their app id; dialogs (windows with a parent)
-- by app id and title, so each dialog of an application has its own
-- place. Places are fractions of the screen, so they also fit a monitor
-- of another size. Windows a manage hook puts somewhere itself
-- (@doRectFloat@, scratchpads) are left alone.
--
-- The places are kept in @~\/.local\/state\/rivermonad\/float-positions@
-- (@$XDG_STATE_HOME@), so they survive restarts and sessions; delete the
-- file to forget them.
module Rivermonad.Hooks.PositionStoreHooks
  ( positionStore
  , positionStoreStartupHook
  , positionStoreLogHook
  , positionStoreFile
  ) where

import qualified Control.Exception as E
import Control.Monad (forM_, when)
import qualified Data.Map.Strict as M
import Data.Maybe (isJust)
import qualified Data.Set as S
import System.Directory (createDirectoryIfMissing, getHomeDirectory, renameFile)
import System.Environment (lookupEnv)
import System.FilePath (takeDirectory, (</>))

import Rivermonad.Core
import Rivermonad.Operations (windows)
import qualified Rivermonad.StackSet as W
import qualified Rivermonad.Util.ExtensibleState as XS

type Place = (Rational, Rational, Rational, Rational)

-- | The places by application, and the windows already looked at.
data Store = Store (M.Map String Place) (S.Set Window)

instance ExtensionClass Store where
  initialValue = Store M.empty S.empty

-- | Remember the places of floating windows.
positionStore :: XConfig -> XConfig
positionStore c = c
  { startupHook = positionStoreStartupHook >> startupHook c
  , logHook = positionStoreLogHook >> logHook c }

-- | Where the places are kept.
positionStoreFile :: IO FilePath
positionStoreFile = do
  state <- lookupEnv "XDG_STATE_HOME"
  home <- getHomeDirectory
  let base = case state of
        Just d | not (null d) -> d
        _ -> home </> ".local" </> "state"
  pure (base </> "rivermonad" </> "float-positions")

-- | Read the places saved by earlier sessions.
positionStoreStartupHook :: X ()
positionStoreStartupHook = do
  path <- io positionStoreFile
  r <- io (E.try (readFile path >>= \s -> length s `seq` pure s) :: IO (Either E.IOException String))
  let saved = case r of
        Right s | [(m, rest)] <- reads s, all (`elem` " \n") rest -> M.fromList (m :: [(String, Place)])
        _ -> M.empty
  -- the windows of a restart are where they were: nothing to do for them
  ws <- gets (W.allWindows . windowset)
  XS.put (Store saved (S.fromList ws))

-- | Put new floating windows in the place remembered for them, and
-- remember the place of the others.
positionStoreLogHook :: X ()
positionStoreLogHook = do
  Store places seen <- XS.get
  ws <- gets windowset
  infos <- gets windowInfo
  -- not the ones that go next to the text cursor (doFloatAtTextCursor)
  centre <- gets (\s -> needsCenter s S.\\ atTextCursor s)
  fs <- gets fullscreen
  dragging <- gets (fmap dragWindow . drag)
  let key w = do
        i <- M.lookup w infos
        if null (wiAppId i) then Nothing
          else Just (if isJust (wiParent i) then wiAppId i ++ "\t" ++ wiTitle i else wiAppId i)
      alive = S.fromList (W.allWindows ws)
      floats = W.floating ws
      -- new windows about to be centred, with a place of their own
      comeBack = [ (w, p) | w <- S.toList alive, S.notMember w seen, S.member w centre, M.member w floats
                          , Just k <- [key w], Just p <- [M.lookup k places] ]
  forM_ comeBack $ \(w, (x, y, wd, ht)) -> do
    windows (W.float w (W.RationalRect x y wd ht))
    modify $ \s -> s { needsCenter = S.delete w (needsCenter s) }
  -- where the floating windows are now (not the ones still to be placed,
  -- nor one that is being dragged: its place is taken when it is dropped)
  let placedNow = S.fromList (map fst comeBack)
      current = M.fromList
        [ (k, clamp (x, y, wd, ht))
        | (w, W.RationalRect x y wd ht) <- M.toList floats
        , S.member w alive, S.notMember w fs, Just w /= dragging
        , S.notMember w centre || S.member w placedNow
        , Just k <- [key w] ]
      places' = M.union current places
  XS.put (Store places' alive)
  when (places' /= places) (io (save places'))

-- | Keep a place inside the screen.
clamp :: Place -> Place
clamp (x, y, w, h) = (lim (1 - w') x, lim (1 - h') y, w', h')
  where
    w' = max (1 / 50) (min 1 w)
    h' = max (1 / 50) (min 1 h)
    lim hi v = max 0 (min hi v)

save :: M.Map String Place -> IO ()
save places = do
  path <- positionStoreFile
  r <- E.try $ do
    createDirectoryIfMissing True (takeDirectory path)
    writeFile (path ++ ".tmp") (show (M.toList places) ++ "\n")
    renameFile (path ++ ".tmp") path
  case r of
    Left (_ :: E.IOException) -> pure ()
    Right () -> pure ()
