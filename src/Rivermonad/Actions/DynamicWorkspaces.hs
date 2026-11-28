-- | Add, remove and rename workspaces while rivermonad runs, as in
-- @XMonad.Actions.DynamicWorkspaces@.
--
-- > , ("M-n",   selectWorkspace)                 -- go to a workspace, or make it
-- > , ("M-S-n", withWorkspace (windows . W.shift)) -- send the window to one
-- > , ("M-C-n", renameWorkspace)
-- > , ("M-<Backspace>", removeEmptyWorkspace)
--
-- 'selectWorkspace' shows the workspaces in a menu (fuzzel): pick one, or
-- type a name that does not exist to create it. New workspaces go after
-- the configured ones, get the layout of the configuration, and are shown
-- by bars and reached by "Rivermonad.Actions.CycleWS" like any other.
-- They are kept across restarts of rivermonad (not across sessions).
--
-- The default @M-1@ … @M-9@ go to the workspaces of the configuration by
-- name. To make them go to the first, second… of the list as it is now:
--
-- > ++ [ ("M-" ++ show n,   withNthWorkspace W.greedyView (n - 1)) | n <- [1 .. 9 :: Int] ]
-- > ++ [ ("M-S-" ++ show n, withNthWorkspace W.shift (n - 1))      | n <- [1 .. 9 :: Int] ]
module Rivermonad.Actions.DynamicWorkspaces
  ( addWorkspace
  , addHiddenWorkspace
  , appendWorkspace
  , removeWorkspace
  , removeWorkspaceByTag
  , removeEmptyWorkspace
  , removeEmptyWorkspaceByTag
  , removeEmptyWorkspaceAfter
  , removeEmptyWorkspaceAfterExcept
  , renameWorkspace
  , renameWorkspaceByName
  , selectWorkspace
  , withWorkspace
  , withNthWorkspace
  , workspaceMenu
  ) where

import Control.Monad (unless, when)
import Data.Maybe (isNothing)

import Rivermonad.Core
import Rivermonad.Operations (editUserWorkspaces, userWorkspaces, windows)
import qualified Rivermonad.StackSet as W
import Rivermonad.Util.Dmenu (menuArgs)

-- | Add a workspace and go to it (just go, if it exists already).
addWorkspace :: String -> X ()
addWorkspace t = unless (null t) $ do
  addHiddenWorkspace t
  windows (W.greedyView t)

-- | Alias of 'addWorkspace': new workspaces always go at the end.
appendWorkspace :: String -> X ()
appendWorkspace = addWorkspace

-- | Add a workspace without going to it.
addHiddenWorkspace :: String -> X ()
addHiddenWorkspace t = unless (null t) $ do
  l <- asks (layoutHook . config)
  windows $ \s ->
    if W.tagMember t s then s else s { W.hidden = W.hidden s ++ [W.Workspace t l Nothing] }
  editUserWorkspaces (\ts -> if t `elem` ts then ts else ts ++ [t])

-- | Remove the current workspace. Another one takes its place on the
-- screen and gets its windows. Nothing happens if it is the only one.
removeWorkspace :: X ()
removeWorkspace = gets (W.currentTag . windowset) >>= removeWorkspaceByTag

-- | Remove a workspace; its windows go to the current one (if it is the
-- current one, to the one that takes its place). A workspace shown on
-- another monitor is not removed.
removeWorkspaceByTag :: String -> X ()
removeWorkspaceByTag t = do
  mine <- userWorkspaces
  ws <- gets windowset
  let spare = [ W.tag w | w <- W.hidden ws, W.tag w `elem` mine, W.tag w /= t ]
  when (t `elem` mine) $ case spare of
    (next : _) | t == W.currentTag ws -> go (W.greedyView next)
    _ | t `elem` map W.tag (W.hidden ws) -> go id
    _ -> pure ()
  where
    go prepare = do
      windows (remove . prepare)
      editUserWorkspaces (filter (/= t))
    remove s = case break ((== t) . W.tag) (W.hidden s) of
      (xs, y : ys) ->
        let cur = W.current s
            wsp = W.workspace cur
        in s { W.current = cur { W.workspace = wsp { W.stack = meld (W.stack wsp) (W.stack y) } }
             , W.hidden = xs ++ ys }
      _ -> s
    -- the windows that arrive go below the ones that were there
    meld Nothing b = b
    meld a Nothing = a
    meld (Just (W.Stack f u d)) (Just b) = Just (W.Stack f u (d ++ W.integrate b))

-- | Remove the current workspace if it has no windows.
removeEmptyWorkspace :: X ()
removeEmptyWorkspace = gets (W.currentTag . windowset) >>= removeEmptyWorkspaceByTag

-- | Remove a workspace if it has no windows.
removeEmptyWorkspaceByTag :: String -> X ()
removeEmptyWorkspaceByTag t = do
  wss <- gets (W.workspaces . windowset)
  when (or [ isNothing (W.stack w) | w <- wss, W.tag w == t ]) (removeWorkspaceByTag t)

-- | Run an action (one that leaves the workspace, like going to another)
-- and then remove the workspace you were on if it was left empty.
--
-- > , ("M-<Right>", removeEmptyWorkspaceAfter nextWS)
removeEmptyWorkspaceAfter :: X () -> X ()
removeEmptyWorkspaceAfter = removeEmptyWorkspaceAfterExcept []

-- | Like 'removeEmptyWorkspaceAfter', but never removes the workspaces
-- named: the ones you want to keep even when empty.
removeEmptyWorkspaceAfterExcept :: [String] -> X () -> X ()
removeEmptyWorkspaceAfterExcept keep act = do
  before <- gets (W.currentTag . windowset)
  act
  after <- gets (W.currentTag . windowset)
  when (before /= after && before `notElem` keep) (removeEmptyWorkspaceByTag before)

-- | Rename the current workspace to the name typed in a menu.
renameWorkspace :: X ()
renameWorkspace = prompt "rename › " [] renameWorkspaceByName

-- | Rename the current workspace. It keeps its place in the list. Nothing
-- happens if the name is taken.
renameWorkspaceByName :: String -> X ()
renameWorkspaceByName new = do
  old <- gets (W.currentTag . windowset)
  taken <- gets (W.tagMember new . windowset)
  mine <- userWorkspaces
  unless (null new || taken || old `notElem` mine) $ do
    windows (W.renameTag old new)
    editUserWorkspaces (map (\t -> if t == old then new else t))

-- | Go to the workspace picked in a menu; a name that does not exist
-- makes a new workspace.
selectWorkspace :: X ()
selectWorkspace = workspaceMenu "workspace › " addWorkspace

-- | Pick a workspace in a menu (or type a new name, which creates it) and
-- run a function on the window set with it:
--
-- > withWorkspace (windows . W.shift)       -- send the focused window there
-- > withWorkspace (windows . copy)          -- copy it there (CopyWindow)
withWorkspace :: (String -> X ()) -> X ()
withWorkspace job = workspaceMenu "workspace › " $ \t -> do
  addHiddenWorkspace t
  job t

-- | Apply a function with the n-th workspace of the list as it is now
-- (0 is the first).
withNthWorkspace :: (String -> WindowSet -> WindowSet) -> Int -> X ()
withNthWorkspace job n = do
  ts <- userWorkspaces
  case drop n ts of
    (t : _) | n >= 0 -> windows (job t)
    _ -> pure ()

-- | The menu of workspaces, with a prompt; the name picked or typed goes
-- to the continuation.
workspaceMenu :: String -> (String -> X ()) -> X ()
workspaceMenu p k = userWorkspaces >>= \ts -> prompt p ts k

prompt :: String -> [String] -> (String -> X ()) -> X ()
prompt p opts k = menuArgs "fuzzel" ["--dmenu", "--prompt", p, "--lines", show (min 12 (length opts))] opts (k . trim)
  where trim = reverse . dropWhile (== ' ') . reverse . dropWhile (== ' ')
