{-# LANGUAGE FlexibleInstances #-}
{-# LANGUAGE MultiParamTypeClasses #-}
-- | The focused window takes most of the screen and the others are folded
-- into strips above and below it, as in @XMonad.Layout.Accordion@: every
-- window keeps a piece on screen, so you see what is there (a column of
-- terminals, logs) and the one you go to opens up.
--
-- > layoutHook = Layout (Accordion ||| Tall 1 (3/100) (1/2))
--
-- @Mirror Accordion@ folds them to the left and right instead.
module Rivermonad.Layout.Accordion
  ( Accordion (..)
  ) where

import Rivermonad.Core
import Rivermonad.Layout (mirrorRect, splitHorizontallyBy, splitVertically)
import qualified Rivermonad.StackSet as W

data Accordion a = Accordion deriving (Show, Read)

instance LayoutClass Accordion a where
  pureLayout _ sc s = zip ups tops ++ [(W.focus s, mainPane)] ++ zip dns bottoms
    where
      ups = reverse (W.up s)
      dns = W.down s
      (top, allButTop) = splitVerticallyBy (1 / 8) sc
      (center, bottom) = splitVerticallyBy (6 / 7) allButTop
      (allButBottom, _) = splitVerticallyBy (7 / 8) sc
      mainPane
        | not (null ups) && not (null dns) = center
        | not (null ups) = allButTop
        | not (null dns) = allButBottom
        | otherwise = sc
      tops = if null ups then [] else splitVertically (length ups) top
      bottoms = if null dns then [] else splitVertically (length dns) bottom
  description _ = "Accordion"

splitVerticallyBy :: Rational -> Rectangle -> (Rectangle, Rectangle)
splitVerticallyBy f r = (mirrorRect a, mirrorRect b)
  where (a, b) = splitHorizontallyBy f (mirrorRect r)
