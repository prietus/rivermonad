-- | A workspace per project, each with its directory and the programs it
-- starts with, as in @XMonad.Actions.DynamicProjects@.
--
-- > projects :: [Project]
-- > projects =
-- >   [ Project "api"  "~/src/api"  (Just (spawn "foot" >> spawn "foot -e nvim ."))
-- >   , Project "docs" "~/src/docs" Nothing
-- >   ]
-- >
-- > main = rivermonad $ dynamicProjects projects def `additionalKeysP`
-- >   [ ("M-o",   switchProjectPrompt)    -- go to a project
-- >   , ("M-S-o", shiftToProjectPrompt)   -- send the focused window to one
-- >   ]
--
-- Going to a project shows its workspace, creating it if needed, and from
-- then on programs started on it ('spawn', the launcher, the terminal
-- key) start in its directory. The first time, while the workspace has no
-- windows, its start hook runs: that is where the terminal and the editor
-- of the project are opened.
--
-- In 'switchProjectPrompt' a name that is not in the list makes a new
-- project, in your home directory ('changeProjectDirPrompt' moves it).
-- Projects made that way are forgotten, with their workspace, when you
-- leave them with no windows; they are kept across restarts of
-- rivermonad, not across sessions. The ones of the configuration stay.
--
-- Every workspace counts as a project: one without an entry is a project
-- in the home directory.
module Rivermonad.Actions.DynamicProjects
  ( Project (..)
  , ProjectName
  , dynamicProjects
  , switchProjectPrompt
  , shiftToProjectPrompt
  , renameProjectPrompt
  , changeProjectDirPrompt
  , switchProject
  , shiftToProject
  , lookupProject
  , currentProject
  , activateProject
  ) where

import qualified Control.Exception as E
import Control.Monad (unless, when)
import qualified Data.Map.Strict as M
import Data.Maybe (fromMaybe, isNothing)
import System.Directory (getHomeDirectory, setCurrentDirectory)

import Rivermonad.Actions.DynamicWorkspaces
import Rivermonad.Core
import Rivermonad.Operations (userWorkspaces, windows)
import qualified Rivermonad.StackSet as W
import Rivermonad.Util.Dmenu (menuArgs)
import qualified Rivermonad.Util.ExtensibleState as XS

type ProjectName = String

data Project = Project
  { projectName      :: !ProjectName      -- ^ also the name of its workspace
  , projectDirectory :: !FilePath         -- ^ @~@ is your home directory
  , projectStartHook :: !(Maybe (X ()))   -- ^ run on entering it while it has no windows
  }

-- | The projects of the configuration, and the workspace last activated.
data ProjectState = ProjectState (M.Map ProjectName Project) (Maybe ProjectName)

instance ExtensionClass ProjectState where
  initialValue = ProjectState M.empty Nothing

-- | The projects made at run time: name and directory.
newtype MadeProjects = MadeProjects [(ProjectName, FilePath)]
  deriving (Show, Read)

instance ExtensionClass MadeProjects where
  initialValue = MadeProjects []
  extensionType = PersistentExtension

-- | Add projects to a configuration.
dynamicProjects :: [Project] -> XConfig -> XConfig
dynamicProjects ps c = c
  { startupHook = XS.modify (\(ProjectState _ prev) -> ProjectState (M.fromList [ (projectName p, p) | p <- ps ]) prev)
                  >> startupHook c
  , logHook = projectsLogHook >> logHook c }

-- | Activate the project of the current workspace when it changes.
projectsLogHook :: X ()
projectsLogHook = do
  name <- gets (W.currentTag . windowset)
  ProjectState static prev <- XS.get
  unless (Just name == prev) $ do
    XS.put (ProjectState static (Just name))
    lookupProject name >>= activateProject . fromMaybe (defProject name)

defProject :: ProjectName -> Project
defProject name = Project name "~/" Nothing

-- | Make a project the active one: programs start in its directory, and
-- its start hook runs if its workspace (the current one) has no windows.
activateProject :: Project -> X ()
activateProject p = do
  ws <- gets (W.integrate' . W.stack . W.workspace . W.current . windowset)
  home <- io getHomeDirectory
  _ <- io (E.try (setCurrentDirectory (expandHome home (projectDirectory p))) :: IO (Either E.IOException ()))
  when (null ws) (fromMaybe (pure ()) (projectStartHook p))

expandHome :: FilePath -> FilePath -> FilePath
expandHome home dir = case dir of
  "~" -> home
  '~' : '/' : rest -> home ++ "/" ++ rest
  _ -> dir

-- | The project with that name, if there is one.
lookupProject :: ProjectName -> X (Maybe Project)
lookupProject name = do
  ProjectState static _ <- XS.get
  MadeProjects made <- XS.get
  pure $ case (M.lookup name static, lookup name made) of
    -- a directory changed at run time wins over the configured one
    (Just p, Just dir) -> Just p { projectDirectory = dir }
    (Just p, Nothing) -> Just p
    (Nothing, Just dir) -> Just (Project name dir Nothing)
    (Nothing, Nothing) -> Nothing

-- | The project of the current workspace.
currentProject :: X Project
currentProject = do
  name <- gets (W.currentTag . windowset)
  fromMaybe (defProject name) <$> lookupProject name

-- | Go to a project. The project you leave is forgotten, with its
-- workspace, if it was made at run time and has no windows.
switchProject :: Project -> X ()
switchProject p = do
  old <- gets (W.workspace . W.current . windowset)
  let name = W.tag old
  ProjectState static _ <- XS.get
  conf <- asks (workspaces . config)
  remember p
  when (isNothing (W.stack old) && name /= projectName p
        && name `notElem` conf && M.notMember name static) $ do
    XS.modify (\(MadeProjects ms) -> MadeProjects (filter ((/= name) . fst) ms))
    -- the new workspace must exist before the old one can go
    addHiddenWorkspace (projectName p)
    removeWorkspaceByTag name
  appendWorkspace (projectName p)

-- | Send the focused window to a project, without going there.
shiftToProject :: Project -> X ()
shiftToProject p = do
  remember p
  addHiddenWorkspace (projectName p)
  windows (W.shift (projectName p))

-- | Keep a project that is not in the configuration.
remember :: Project -> X ()
remember p = do
  ProjectState static _ <- XS.get
  known <- lookupProject (projectName p)
  when (isNothing known && M.notMember (projectName p) static) $
    XS.modify (\(MadeProjects ms) -> MadeProjects (ms ++ [(projectName p, projectDirectory p)]))

-- | Pick a project in a menu and go to it; a new name makes a project.
switchProjectPrompt :: X ()
switchProjectPrompt = projectPrompt "project › " switchProject

-- | Pick a project in a menu and send the focused window to it.
shiftToProjectPrompt :: X ()
shiftToProjectPrompt = projectPrompt "send to project › " shiftToProject

-- | Rename the current project (and its workspace) to the name typed.
renameProjectPrompt :: X ()
renameProjectPrompt = prompt "rename project › " [] $ \new -> do
  p <- currentProject
  taken <- gets (W.tagMember new . windowset)
  unless (null new || taken) $ do
    renameWorkspaceByName new
    ProjectState static _ <- XS.get
    XS.put (ProjectState (M.insert new p { projectName = new } (M.delete (projectName p) static)) (Just new))
    XS.modify (\(MadeProjects ms) -> MadeProjects
      ([ m | m <- ms, fst m /= projectName p, fst m /= new ] ++ [(new, projectDirectory p)]))

-- | Change the directory of the current project to the one typed.
changeProjectDirPrompt :: X ()
changeProjectDirPrompt = do
  p <- currentProject
  prompt "directory › " [projectDirectory p] $ \dir -> unless (null dir) $ do
    XS.modify (\(MadeProjects ms) -> MadeProjects (filter ((/= projectName p) . fst) ms ++ [(projectName p, dir)]))
    cur <- currentProject
    home <- io getHomeDirectory
    _ <- io (E.try (setCurrentDirectory (expandHome home (projectDirectory cur))) :: IO (Either E.IOException ()))
    pure ()

-- | A menu of the projects and the workspaces; a name that is in neither
-- is a new project in the home directory.
projectPrompt :: String -> (Project -> X ()) -> X ()
projectPrompt p k = do
  ProjectState static _ <- XS.get
  MadeProjects made <- XS.get
  ws <- userWorkspaces
  let names = M.keys static ++ [ n | (n, _) <- made, M.notMember n static ]
      opts = names ++ [ t | t <- ws, t `notElem` names ]
  prompt p opts $ \name -> unless (null name) $
    lookupProject name >>= k . fromMaybe (defProject name)

prompt :: String -> [String] -> (String -> X ()) -> X ()
prompt p opts k = menuArgs "fuzzel" ["--dmenu", "--prompt", p, "--lines", show (min 12 (length opts))] opts (k . trim)
  where trim = reverse . dropWhile (== ' ') . reverse . dropWhile (== ' ')
