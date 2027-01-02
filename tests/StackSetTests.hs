-- | Small self-contained checks for the pure parts (no QuickCheck needed).
module Main (main) where

import Control.Monad (unless)
import Data.List (nub, sort)
import qualified Data.Map as M
import qualified Data.Set as S
import System.Exit (exitFailure)

import Rivermonad.Config (defaultConfig)
import qualified Rivermonad.JSON as J
import Rivermonad.Operations (TileDrop (..), dropZone)
import Rivermonad.Keysym
import Rivermonad.Layout
import Rivermonad.Layout.Accordion (Accordion (..))
import Rivermonad.Layout.Dwindle (Chirality (..), Direction2D (..), Dwindle (..))
import Rivermonad.Layout.Grid (arrange)
import qualified Rivermonad.Layout.Spiral as Sp
import Rivermonad.Layout.LayoutModifier (LayoutModifier (..))
import Rivermonad.Layout.Spacing (Spacing (..))
import Rivermonad.Layout.ResizableTile (ResizableTall (..))
import Rivermonad.Layout.ThreeColumns (ThreeCol (..))
import Rivermonad.Util.EZConfig (readKey)
import qualified Rivermonad.StackSet as W

type T = W.StackSet String () Int Int ()

fresh :: T
fresh = W.new () ["1", "2", "3"] [(), ()]

check :: String -> Bool -> IO Bool
check name ok = do
  putStrLn ((if ok then "ok    " else "FAIL  ") ++ name)
  pure ok

invariant :: T -> Bool
invariant s = let ws = concatMap (W.integrate' . W.stack) (W.workspaces s)
              in ws == nub ws && sort (map W.tag (W.workspaces s)) == ["1", "2", "3"]

main :: IO ()
main = do
  let s1 = foldr W.insertUp fresh [1 .. 5]
      s2 = W.shift "2" s1
      s3 = W.view "2" s2
      s4 = W.greedyView "3" s3
      s5 = W.delete 3 (W.float 3 (W.RationalRect 0 0 1 1) s1)
      copied = W.mapWorkspace (\w -> w { W.stack = W.differentiate [1, 2, 1] }) fresh
      tiles = tile (1 / 2) (Rectangle 0 0 1000 800) 1 3
      full = maybe [] (pureLayout (Tall 1 (3 / 100) (1 / 2) :: Tall Int) (Rectangle 0 0 100 100))
                       (W.differentiate [1, 2, 3 :: Int])
      shrunk = pureMessage (Tall 1 (1 / 10) (1 / 2) :: Tall Int) (SomeMessage Shrink)
      mirrored = maybe [] (pureLayout (Tall 1 (3 / 100) (1 / 2) :: Tall Int) (Rectangle 0 0 100 100))
                       (W.differentiate [1, 2 :: Int])
  rs <- sequence
    [ check "allWindowsSet agrees with allWindows across workspaces"
        (all (\ws -> W.allWindowsSet ws == S.fromList (W.allWindows ws)) [fresh, s1, s2, s3, s4, s5, copied])
    , check "insertUp focuses the new window" (W.peek s1 == Just 1)
    , check "insertUp keeps windows unique" (invariant s1 && length (W.index s1) == 5)
    , check "shift moves the focused window" (W.findTag 1 s2 == Just "2" && W.peek s2 /= Just 1)
    , check "view switches screens for visible workspaces" (W.currentTag s3 == "2" && W.screen (W.current s3) == 1)
    , check "greedyView pulls hidden workspace" (W.currentTag s4 == "3" && invariant s4)
    , check "focusWindow finds windows on other workspaces" (W.peek (W.focusWindow 1 s2) == Just 1)
    , check "focusUp/focusDown are inverse" (W.focusUp (W.focusDown s1) == s1)
    , check "swapMaster puts focus first" (let s = W.swapMaster (W.focusDown s1) in take 1 (W.index s) == maybe [] pure (W.peek s))
    , check "inserting before/after preserves focus and all other windows" $
        and [ let src = W.focusWindow a s1
                  (prefix, suffix) = break (== b) (filter (/= a) [1..5])
                  before = W.insertBefore b src
                  after = W.insertAfter b src
              in W.peek before == Just a && W.peek after == Just a
                 && W.index before == prefix ++ [a] ++ suffix
                 && W.index after == prefix ++ [b,a] ++ drop 1 suffix
                 && invariant before && invariant after
            | a <- [1..5], b <- [1..5], a /= b ]
    , check "inserting next to self or absent target does nothing" $
        W.insertBefore 1 s1 == s1 && W.insertAfter 1 s2 == s2 && W.insertBefore 2 fresh == fresh
    , check "drop edges use relative distance and a central swap zone" $
        map (dropZone (Rectangle (-200) 50 200 100))
          [(-200,100),(-1,100),(-100,50),(-100,149),(-100,100),(-151,100),(-150,100),(-170,60)]
          == [DropLeft,DropRight,DropTop,DropBottom,DropCentre,DropLeft,DropCentre,DropTop]
    , check "swapWith keeps focus, order and all other workspaces" $
        and [ let src = W.focusWindow a s1
                  dst = W.swapWith b src
                  swap x | x == a = b
                         | x == b = a
                         | otherwise = x
              in W.peek dst == Just a && W.index dst == map swap (W.index src)
                 && W.swapWith b dst == src && invariant dst
            | a <- [1..5], b <- [1..5] ]
    , check "swapWith ignores targets on other workspaces" (W.swapWith 1 s2 == s2)
    , check "delete removes window and float" (not (W.member 3 s5) && M.notMember 3 (W.floating s5))
    , check "tile: master takes half" (map rect_width tiles == [500, 500, 500] && map rect_height tiles == [800, 400, 400])
    , check "Tall places every window" (length full == 3)
    , check "Shrink reduces the master ratio" (fmap tallRatio shrunk == Just (2 / 5))
    , check "Tall splits two windows side by side" (map (rect_x . snd) mirrored == [0, 50])
    , check "layouts round-trip through Read" (fmap show (readsTall (show (Tall 2 (1 / 10) (1 / 3) :: Tall Int))) == Just (show (Tall 2 (1 / 10) (1 / 3) :: Tall Int)))
    , check "EZConfig: M-S-<Return>" (readKey defaultConfig "M-S-<Return>" == Just (mod4Mask + shiftMask, xK_Return))
    , check "EZConfig: C-M1-x and <XF86AudioMute>" (readKey defaultConfig "C-M1-x" == Just (controlMask + mod1Mask, xK_x)
                                                    && readKey defaultConfig "<XF86AudioMute>" == Just (0, xK_XF86AudioMute))
    , check "EZConfig: aliases and errors" (readKey defaultConfig "M-<Esc>" == Just (mod4Mask, xK_Escape)
                                            && readKey defaultConfig "M-<Nope>" == Nothing && readKey defaultConfig "M-" == Nothing)
    , check "Grid covers the screen without overlap" (gridOk 5 && gridOk 7 && gridOk 1)
    , check "Dwindle, Spiral, Squeeze, spiral and Accordion cover the screen without overlap"
        (and [ covers (pureLayout l area) n | n <- [1 .. 7]
             , l <- [Dwindle R CW 1 1.1, Dwindle D CCW 1.5 1.1, Spiral L CW 1 1.1, Squeeze U 2 1.1 :: Dwindle Int] ]
         && and [ covers (pureLayout (Sp.spiral (6 / 7) :: Sp.SpiralWithDir Int) area) n | n <- [1 .. 7] ]
         && and [ covers (pureLayout (Accordion :: Accordion Int) area) n | n <- [1 .. 7] ])
    , check "Dwindle halves towards the corner" (map snd (pureLayout (Dwindle R CW 1 1.1 :: Dwindle Int) area (W.Stack 1 [] [2, 3]))
        == [Rectangle 0 0 500 800, Rectangle 500 0 500 400, Rectangle 500 400 500 400])
    , check "ThreeColMid puts the master in the middle" (threeMid == [250, 750, 750, 0])
    , check "ResizableTall honours relative heights" (map (rect_height . snd) resizable == [800, 200, 600])
    , check "gapsWithEdge 1: one pixel between windows and to every edge" gapsOk
    , check "mirrorRect is an involution" (mirrorRect (mirrorRect (Rectangle 1 2 3 4)) == Rectangle 1 2 3 4)
    , check "JSON preserves field order, separators, escaping and number formatting"
        (J.render (J.obj [("a\"", J.JArr [J.JNull, J.JBool False, J.JNum 2, J.JNum (-0.5)])
                         , ("b", J.str "中文😀\n\r\t\\\x1f"), ("c", J.obj []), ("d", J.JArr [])])
          == "{\"a\\\"\":[null,false,2,-0.5],\"b\":\"中文😀\\n\\r\\t\\\\\\u001f\",\"c\":{},\"d\":[]}")
    ]
  unless (and rs) exitFailure
  where
    area = Rectangle 0 0 1000 800
    -- gapsWithEdge 1 on two Tall windows: the screen is inset (1,1,0,0),
    -- every window (0,0,1,1).
    gapsOk =
      let sp = Spacing 1 True False True True :: Spacing Int
          screen' = Rectangle 1 1 999 799
          tiled = maybe [] (pureLayout (Tall 1 (3 / 100) (1 / 2) :: Tall Int) screen') (W.differentiate [1, 2 :: Int])
          rs = map snd (fst (pureModifier sp area (W.differentiate [1, 2]) tiled))
      in case rs of
           [a, b] -> rect_x a == 1 && rect_y a == 1                                -- left/top edge: 1 px
                     && rect_x b - (rect_x a + rect_width a) == 1                  -- between: 1 px
                     && 1000 - (rect_x b + rect_width b) == 1                      -- right edge: 1 px
                     && 800 - (rect_y a + rect_height a) == 1                      -- bottom edge: 1 px
           _ -> False
    -- n windows (the focus in the middle of the stack) get n rectangles
    -- inside the screen that add up to it and do not overlap
    covers lay n =
      let k = n `div` 2
          rs' = map snd (lay (W.Stack (k + 1) (reverse [1 .. k]) [k + 2 .. n :: Int]))
          inside (Rectangle x y w h) = x >= 0 && y >= 0 && w > 0 && h > 0 && x + w <= 1000 && y + h <= 800
          apart (Rectangle x y w h) (Rectangle x2 y2 w2 h2) = x + w <= x2 || x2 + w2 <= x || y + h <= y2 || y2 + h2 <= y
      in length rs' == n && all inside rs' && sum [ rect_width r * rect_height r | r <- rs' ] == 1000 * 800
         && and [ apart a b | (i, a) <- zip [0 :: Int ..] rs', (j, b) <- zip [0 ..] rs', i < j ]
    gridOk n = let rs' = map snd (arrange 1 area [1 .. n :: Int])
               in length rs' == n && sum [ rect_width r * rect_height r | r <- rs' ] == 1000 * 800
    threeMid = map (rect_x . snd) (maybe [] (pureLayout (ThreeColMid 1 (3 / 100) (1 / 2) :: ThreeCol Int) area)
                                     (W.differentiate [1, 2, 3, 4 :: Int]))
    resizable = maybe [] (pureLayout (ResizableTall 1 (3 / 100) (1 / 2) [1, 1, 3] :: ResizableTall Int) area)
                  (W.differentiate [1, 2, 3 :: Int])
    readsTall :: String -> Maybe (Tall Int)
    readsTall str = case reads str of
      [(x, "")] -> Just x
      _ -> Nothing
