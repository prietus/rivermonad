{-# LANGUAGE FlexibleInstances #-}
{-# LANGUAGE MultiParamTypeClasses #-}
-- | Every new window takes a share of what the previous one left, as in
-- @XMonad.Layout.Dwindle@. Three shapes:
--
-- * 'Dwindle': the splits alternate between two directions, so the
--   windows shrink towards a corner (the layout Hyprland calls dwindle);
-- * 'Spiral': the splits turn, so the windows wind towards the centre;
-- * 'Squeeze': all the splits go the same way, a row or column where each
--   window is a fixed ratio smaller than the one before.
--
-- > layoutHook = Layout (Dwindle R CW 1 1.1 ||| Spiral R CW 1.5 1.1 ||| Squeeze D 2 1.1)
--
-- The first number is the size of a window relative to the rest that
-- follows it (1 = halves, 1.5 = three fifths); the last one is the factor
-- @Shrink@ and @Expand@ (@M-h@, @M-l@) change it by.
module Rivermonad.Layout.Dwindle
  ( Dwindle (..)
  , Chirality (..)
  , Direction2D (..)
  ) where

import Rivermonad.Core
import Rivermonad.Layout (Resize (..))
import Rivermonad.StackSet (integrate)
import Rivermonad.Util.Types (Direction2D (..))

-- | Which way the splits turn.
data Chirality = CCW | CW deriving (Show, Read, Eq)

data Dwindle a
  = Dwindle !Direction2D !Chirality !Rational !Rational
    -- ^ the direction of the second window, the turn, the ratio and its step
  | Spiral !Direction2D !Chirality !Rational !Rational
  | Squeeze !Direction2D !Rational !Rational
    -- ^ the direction the windows are stacked in, the ratio and its step
  deriving (Show, Read)

instance LayoutClass Dwindle a where
  pureLayout (Dwindle dir rot ratio _) r = dwindle alternate dir rot ratio r . integrate
  pureLayout (Spiral dir rot ratio _) r = dwindle rotate dir rot ratio r . integrate
  pureLayout (Squeeze dir ratio _) r = squeeze dir ratio r . integrate

  pureMessage (Dwindle dir rot ratio delta) m = (\x -> Dwindle dir rot x delta) <$> changeRatio ratio delta m
  pureMessage (Spiral dir rot ratio delta) m = (\x -> Spiral dir rot x delta) <$> changeRatio ratio delta m
  pureMessage (Squeeze dir ratio delta) m = (\x -> Squeeze dir x delta) <$> changeRatio ratio delta m

  description Dwindle {} = "Dwindle"
  description Spiral {} = "Spiral"
  description Squeeze {} = "Squeeze"

changeRatio :: Rational -> Rational -> SomeMessage -> Maybe Rational
changeRatio ratio delta m = change <$> fromMessage m
  where
    step = if delta > 0 then delta else 1
    change Expand = min 50 (ratio * step)
    change Shrink = max (1 / 50) (ratio / step)

type Axes = (Int, Int)

dirAxes :: Direction2D -> Axes
dirAxes L = (-1, 0)
dirAxes R = (1, 0)
dirAxes U = (0, -1)
dirAxes D = (0, 1)

-- | The next split: turned, and turning the same way after it.
rotate :: Axes -> Chirality -> (Axes, Chirality)
rotate (x, y) CW = ((-y, x), CW)
rotate (x, y) CCW = ((y, -x), CCW)

-- | The next split: turned, and turning back after it.
alternate :: Axes -> Chirality -> (Axes, Chirality)
alternate a CW = (fst (rotate a CW), CCW)
alternate a CCW = (fst (rotate a CCW), CW)

dwindle :: (Axes -> Chirality -> (Axes, Chirality)) -> Direction2D -> Chirality -> Rational
        -> Rectangle -> [a] -> [(a, Rectangle)]
dwindle next dir rot0 ratio rect0 = go rect0 (dirAxes dir) rot0
  where
    go _ _ _ [] = []
    go r _ _ [w] = [(w, r)]
    go r axes rot (w : ws) = (w, here) : go rest axes' rot' ws
      where
        (here, rest) = splitRect r ratio axes
        (axes', rot') = next axes rot

squeeze :: Direction2D -> Rational -> Rectangle -> [a] -> [(a, Rectangle)]
squeeze dir ratio rect0 ws = zip ws (go rect0 ratios)
  where
    n = length ws
    q = if ratio > 0 then ratio else 1
    -- window i (from the last, the smallest) is q times the one after it
    sizes = take n (iterate (* q) 1)
    -- the share of each window against all the ones after it
    ratios = [ s / rest | (s, rest) <- reverse (zip sizes (scanl (+) 0 sizes)), rest > 0 ]
    go r [] = [r]
    go r (x : xs) = here : go rest xs
      where (here, rest) = splitRect r x (dirAxes dir)

-- | Split a rectangle in two; the first piece is @ratio@ times the
-- second, which lies along the axes given.
splitRect :: Rectangle -> Rational -> Axes -> (Rectangle, Rectangle)
splitRect (Rectangle x y w h) ratio (ax, ay)
  | ax == 1 = (Rectangle x y w1 h, Rectangle (x + w1) y w2 h)
  | ax == -1 = (Rectangle (x + w2) y w1 h, Rectangle x y w2 h)
  | ay == 1 = (Rectangle x y w h1, Rectangle x (y + h1) w h2)
  | otherwise = (Rectangle x (y + h2) w h1, Rectangle x y w h2)
  where
    portion = if ratio > 0 then ratio / (ratio + 1) else 1 / 2
    w1 = round (fromIntegral w * portion)
    w2 = w - w1
    h1 = round (fromIntegral h * portion)
    h2 = h - h1
