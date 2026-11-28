-- | Types shared by several modules, as in @XMonad.Util.Types@.
module Rivermonad.Util.Types
  ( Direction2D (..)
  ) where

-- | Up, down, left and right on screen.
data Direction2D = U | D | L | R
  deriving (Show, Read, Eq, Ord, Enum, Bounded)
