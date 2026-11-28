{-# LANGUAGE FlexibleInstances #-}
{-# LANGUAGE MultiParamTypeClasses #-}
-- | One window at a time, with a bar of tabs above it that names them
-- all, as in @XMonad.Layout.Tabbed@ (and the tabbed containers of i3 and
-- sway).
--
-- > layoutHook = Layout (simpleTabbed ||| Tall 1 (3/100) (1/2))
--
-- The window shown is the focused one; move between tabs with the keys
-- that move the focus (@M-j@, @M-k@, @M-Tab@) and reorder them with the
-- ones that swap windows (@M-S-j@, @M-S-k@). With a single window there
-- is no bar; 'tabbedAlways' shows it even then.
--
-- The look is a 'Theme':
--
-- > myTabs = tabbed def
-- >   { activeColor = "#89b4fa", activeTextColor = "#1e1e2e", activeBorderColor = "#89b4fa"
-- >   , inactiveColor = "#1e1e2e", inactiveTextColor = "#a6adc8", inactiveBorderColor = "#313244"
-- >   , fontName = "Inter Medium 10", decoHeight = 26 }
--
-- The bar is drawn by rivermonad and does not take clicks: tabs are
-- changed from the keyboard. Layout modifiers that move windows (gaps
-- with "Rivermonad.Layout.Spacing") move the bar with its window.
module Rivermonad.Layout.Tabbed
  ( simpleTabbed
  , tabbed
  , simpleTabbedAlways
  , tabbedAlways
  , Tabbed (..)
  , Theme
  , TabTheme (..)
  ) where

import Control.Monad (when)
import qualified Data.Map.Strict as M

import Rivermonad.Core
import qualified Rivermonad.StackSet as W

-- | The look of the bar ('def' for the default one).
type Theme = TabTheme

-- | Whether the bar is there with a single window, and the theme.
data Tabbed a = Tabbed !Bool !TabTheme
  deriving (Show, Read)

-- | Tabs with the default theme.
simpleTabbed :: Tabbed Window
simpleTabbed = tabbed def

-- | Tabs with a theme of yours.
tabbed :: Theme -> Tabbed Window
tabbed = Tabbed False

-- | Like 'simpleTabbed', with the bar also when there is one window.
simpleTabbedAlways :: Tabbed Window
simpleTabbedAlways = tabbedAlways def

tabbedAlways :: Theme -> Tabbed Window
tabbedAlways = Tabbed True

instance LayoutClass Tabbed Window where
  doLayout (Tabbed always th) (Rectangle x y w h) s = do
    let ws = W.integrate s
        bar = always || length ws > 1
        -- no bar if it would leave no room for the window
        bh = if bar && decoHeight th > 0 && decoHeight th < h `div` 2 then decoHeight th else 0
    when (bh > 0) $ modify $ \st -> st
      { tabBars = M.insert (W.focus s) (TabBar ws (length (W.up s)) th) (tabBars st) }
    pure ([(W.focus s, Rectangle x (y + bh) w (h - bh))], Nothing)
  description _ = "Tabbed"
