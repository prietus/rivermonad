{-# LANGUAGE FlexibleInstances #-}
{-# LANGUAGE MultiParamTypeClasses #-}
-- | Windows in a spiral that winds towards the centre, each one a
-- Fibonacci step smaller than the one before, as in
-- @XMonad.Layout.Spiral@.
--
-- > layoutHook = Layout (spiral (6/7) ||| Tall 1 (3/100) (1/2))
--
-- The number is how fast the windows shrink: 1 is the plain Fibonacci
-- spiral, less than 1 gives the first windows less room. @Shrink@ and
-- @Expand@ (@M-h@, @M-l@) change it. For halves instead of Fibonacci
-- steps, see "Rivermonad.Layout.Dwindle".
module Rivermonad.Layout.Spiral
  ( spiral
  , spiralWithDir
  , Rotation (..)
  , Direction (..)
  , SpiralWithDir
  ) where

import Data.Ratio (denominator, numerator, (%))

import Rivermonad.Core
import Rivermonad.Layout (Resize (..))
import Rivermonad.StackSet (integrate)

data Rotation = CW | CCW deriving (Show, Read, Eq)

-- | Where the second window goes, seen from the first.
data Direction = East | South | West | North deriving (Show, Read, Eq, Enum)

data SpiralWithDir a = SpiralWithDir Direction Rotation Rational
  deriving (Show, Read)

-- | A spiral that starts to the right and turns clockwise.
spiral :: Rational -> SpiralWithDir a
spiral = spiralWithDir East CW

spiralWithDir :: Direction -> Rotation -> Rational -> SpiralWithDir a
spiralWithDir = SpiralWithDir

instance LayoutClass SpiralWithDir a where
  pureLayout (SpiralWithDir dir rot scale) sc stack = zip ws rects
    where
      ws = integrate stack
      ratios = blend scale (reverse (take (length ws - 1) (mkRatios (drop 1 fibs))))
      rects = divideRects (zip ratios dirs) sc
      dirs = dropWhile (/= dir) $ case rot of
        CW -> cycle [East .. North]
        CCW -> cycle [North, West, South, East]
  pureMessage (SpiralWithDir dir rot scale) m = resize <$> fromMessage m
    where
      resize Expand = SpiralWithDir dir rot ((21 % 20) * scale)
      resize Shrink = SpiralWithDir dir rot ((20 % 21) * scale)
  description _ = "Spiral"

fibs :: [Integer]
fibs = 1 : 1 : zipWith (+) fibs (drop 1 fibs)

mkRatios :: [Integer] -> [Rational]
mkRatios (x1 : x2 : xs) = (x1 % x2) : mkRatios (x2 : xs)
mkRatios _ = []

-- | Scale the ratios, the first ones the most.
blend :: Rational -> [Rational] -> [Rational]
blend scale ratios = zipWith (+) ratios scaleFactors
  where
    len = length ratios
    step = (scale - 1) / fromIntegral (max 1 len)
    scaleFactors = map (* step) (reverse (take len [0 ..]))

divideRects :: [(Rational, Direction)] -> Rectangle -> [Rectangle]
divideRects [] r = [r]
divideRects ((ratio, d) : xs) r = r1 : divideRects xs r2
  where (r1, r2) = divideRect ratio d r

-- | Split a rectangle: the first piece stays, the second lies in the
-- direction given.
divideRect :: Rational -> Direction -> Rectangle -> (Rectangle, Rectangle)
divideRect ratio dir (Rectangle x y w h) = case dir of
  East -> let (w1, w2) = chop ratio w in (Rectangle x y w1 h, Rectangle (x + w1) y w2 h)
  South -> let (h1, h2) = chop ratio h in (Rectangle x y w h1, Rectangle x (y + h1) w h2)
  West -> let (w1, w2) = chop (1 - ratio) w in (Rectangle (x + w1) y w2 h, Rectangle x y w1 h)
  North -> let (h1, h2) = chop (1 - ratio) h in (Rectangle x (y + h1) w h2, Rectangle x y w h1)

chop :: Rational -> Int -> (Int, Int)
chop rat n = (f, n - f)
  where f = max 0 (min n (fromInteger ((fromIntegral n * numerator rat) `div` denominator rat)))
