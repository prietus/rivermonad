-- | Windows that want attention, as in @XMonad.Hooks.UrgencyHook@: a
-- terminal whose program rang the bell, a browser that was handed a link,
-- a chat with a new message.
--
-- It needs river-fx 0.5.2.fx6 or newer (river-fx-v1 version 7): river
-- itself ignores both requests. rivermonad keeps the windows that asked
-- until they get the focus, and says which in the state of its IPC socket
-- (@"urgent"@ on the window and on its workspace), so a bar can mark
-- them. This module is what to do about them from the configuration:
--
-- > , ("M-u", "Go to the window that wants attention", focusUrgent)
--
-- or, to have such a window come to the front by itself:
--
-- > main = rivermonad $ withUrgencyHook focusUrgent myConfig
--
-- What counts as wanting attention is up to the application: foot rings
-- the system bell by default (@[bell] system=yes@), and asks to be
-- activated with @urgent=yes@.
module Rivermonad.Hooks.UrgencyHook
  ( readUrgents
  , withUrgents
  , focusUrgent
  , clearUrgents
  , withUrgencyHook
  , AttentionReason (..)
  , withUrgencyHook'
  ) where

import Control.Monad (when)
import qualified Data.Set as S

import Rivermonad.Core
import Rivermonad.Operations (queue, windows)
import qualified Rivermonad.StackSet as W
import Rivermonad.Wayland.Protocol

-- | The windows that want attention, in no particular order.
readUrgents :: X [Window]
readUrgents = gets (S.toList . urgent)

-- | Do something with the windows that want attention.
withUrgents :: ([Window] -> X a) -> X a
withUrgents f = readUrgents >>= f

-- | Go to a window that wants attention, on whatever workspace it is.
-- Nothing happens when there is none.
focusUrgent :: X ()
focusUrgent = withUrgents $ \ws -> case ws of
  (w : _) -> windows (W.focusWindow w)
  [] -> pure ()

-- | Forget that any window wanted attention.
clearUrgents :: X ()
clearUrgents = modify $ \s -> s { urgent = S.empty }

-- | Why a window wants attention.
data AttentionReason
  = Bell         -- ^ its client rang the system bell for it
  | Activation   -- ^ its client asked for it to be activated
  deriving (Eq, Show)

-- | Run an action whenever a window that has not the focus asks for
-- attention, after rivermonad has noted it.
withUrgencyHook :: X () -> XConfig -> XConfig
withUrgencyHook act = withUrgencyHook' (\_ _ -> act)

-- | Like 'withUrgencyHook', the action getting the window and the reason.
withUrgencyHook' :: (Window -> AttentionReason -> X ()) -> XConfig -> XConfig
withUrgencyHook' act conf = conf
  { handleEventHook = \e -> do
      case e of
        EvRiverFxV1 _ (RiverFxV1Attention w r) -> do
          ws <- gets windowset
          -- the action runs in the next manage sequence, when the window
          -- is already among the urgent ones
          when (W.member w ws && W.peek ws /= Just w) $
            queue (act w (if r == riverFxV1AttentionReasonActivation then Activation else Bell))
        _ -> pure ()
      handleEventHook conf e
  }
