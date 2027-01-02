-- | A click-through, destination decoration for drag and drop.
module Rivermonad.DropPreview (syncPreview, forgetPreview) where

import Control.Exception (finally)
import Control.Monad (guard, when)
import qualified Data.Map.Strict as M
import qualified Data.Set as S
import qualified Rivermonad.StackSet as W
import Data.Bits (shiftL, shiftR, (.|.))
import Data.Word (Word32)
import Foreign.C.Types (CInt (..))
import System.Posix.IO (closeFd)
import System.Posix.Types (Fd (..))

import Rivermonad.Core
import Rivermonad.Operations (TileDrop, applyDrop)
import qualified Rivermonad.Util.ExtensibleState as XS
import Rivermonad.Wayland.Protocol
import Rivermonad.Wayland.Wire (ObjectId)

foreign import ccall safe "rivermonad_drop_fd"
  dropFd :: CInt -> CInt -> Word32 -> IO CInt

data Preview = Idle | Active !Window !Rectangle !Word32 !ObjectId !ObjectId !ObjectId

instance ExtensionClass Preview where
  initialValue = Idle

-- Run the post-drop layout in a separate XState so layout modifiers,
-- tab bars and border overrides cannot change the live workspace.
destination :: (Window, TileDrop) -> X (Maybe (Window, Rectangle))
destination move = do
  st <- get
  conf <- ask
  let ws = applyDrop move (windowset st)
      scr = W.current ws
      wsp = W.workspace scr
      tiled = wsp { W.stack = W.stack wsp >>= W.filter (`M.notMember` W.floating ws) }
      trial = st { windowset = ws, drag = Nothing, tabBars = M.empty, borderWidths = M.empty }
  case W.peek ws of
    Just source | S.member source (shownWindows st), S.member (fst move) (shownWindows st)
                , Just (sx,sy) <- M.lookup source (shownPos st) -> do
      ((tiles,_),_) <- io $ runX conf trial (runLayout tiled (sdRect (W.screenDetail scr)))
      -- Attach above the raised source so it cannot obscure the fill.
      -- The offset cancels pointer motion and keeps the preview stationary.
      pure $ do
        rect@(Rectangle x y w h) <- lookup source tiles
        -- Dropping next to a neighbour may leave the source in place.
        -- Compare absolute slots before translating to the moving surface.
        dr <- drag st
        guard (rect /= dragStart dr)
        guard (Just rect /= (M.lookup source (windowInfo st) >>= wiGeom))
        if w > 0 && h > 0 && w <= 16384 && h <= 16384
          then Just (source, Rectangle (x-sx) (y-sy) w h)
          else Nothing
    _ -> pure Nothing

forgetPreview :: Window -> X ()
forgetPreview w = do
  old <- XS.get
  case old of
    Active target _ _ _ _ _ | target == w -> clear old
    _ -> pure ()

clear :: Preview -> X ()
clear Idle = pure ()
clear (Active _ _ _ surf deco buf) = do
  c <- asks conn
  io $ do
    riverDecorationV1Destroy c deco
    wlSurfaceDestroy c surf
    wlBufferDestroy c buf
  XS.put Idle

-- Border channels are already premultiplied. Apply the same 80% factor
-- to RGB and alpha, rounding once when packing wl_shm ARGB8888.
type BorderColor = (Word32, Word32, Word32, Word32)

previewPixel :: BorderColor -> Word32
previewPixel (r,g,b,a) =
  channel a `shiftL` 24 .|. channel r `shiftL` 16 .|. channel g `shiftL` 8 .|. channel b
  where channel c = ((c `shiftR` 24) * 4 + 2) `div` 5

-- | Moving within the same zone does not allocate or submit a new buffer.
syncPreview :: Maybe ((Window, TileDrop), BorderColor) -> X ()
syncPreview marker = do
  old <- XS.get
  g <- asks globals
  wanted <- case (marker, gCompositor g, gShm g) of
    (Just (move, color), Just comp, Just shm) -> do
      result <- userCodeDef Nothing (destination move)
      pure (fmap (\(source,r) -> (source,r,previewPixel color,comp,shm)) result)
    _ -> pure Nothing
  case (old, wanted) of
    (_, Nothing) -> clear old
    (Active w rect pixel surf deco buf, Just (target, r, next, _, _))
      | pixel == next && w == target && rect == r -> pure ()
      | pixel == next && w == target && rect_width rect == rect_width r && rect_height rect == rect_height r -> do
          c <- asks conn
          io (riverDecorationV1SetOffset c deco (fromIntegral (rect_x r)) (fromIntegral (rect_y r)))
          XS.put (Active w r pixel surf deco buf)
    (_, Just (target, r@(Rectangle x y w h), pixel, comp, shm)) -> do
      clear old
      c <- asks conn
      fd <- io $ dropFd (fromIntegral w) (fromIntegral h) pixel
      when (fd >= 0) $ do
        preview <- io $ do
          pool <- wlShmCreatePool c shm (Fd fd) (fromIntegral (4*w*h)) `finally` closeFd (Fd fd)
          buf <- wlShmPoolCreateBuffer c pool 0 (fromIntegral w) (fromIntegral h)
                    (fromIntegral (4*w)) wlShmFormatArgb8888
          wlShmPoolDestroy c pool
          surf <- wlCompositorCreateSurface c comp
          region <- wlCompositorCreateRegion c comp
          wlSurfaceSetInputRegion c surf region
          wlRegionDestroy c region
          deco <- riverWindowV1GetDecorationAbove c target surf
          riverDecorationV1SetOffset c deco (fromIntegral x) (fromIntegral y)
          wlSurfaceAttach c surf buf 0 0
          wlSurfaceDamageBuffer c surf 0 0 (fromIntegral w) (fromIntegral h)
          riverDecorationV1SyncNextCommit c deco
          wlSurfaceCommit c surf
          pure (Active target r pixel surf deco buf)
        XS.put preview
