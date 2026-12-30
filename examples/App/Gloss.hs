module App.Gloss (main, frameStep, draw, handle) where

import Control.Concurrent.Async (link, withAsync)
import Control.Monad.State (execStateT)
import Data.IORef
import Graphics.Gloss.Interface.IO.Game hiding (cyan)
import System.Exit (exitSuccess)
import App.Flight
import Tilde.Loop
import Tilde.Mailbox

-- Keep draining even while simulation time is frozen.
frameStep :: Mailbox FlightCmd -> Flight -> IO Flight
frameStep mb f = tick <$> execStateT (drain mb) f

handle :: Event -> Flight -> Flight
handle (EventKey (Char c) Down _ _) = key c
handle (EventKey (SpecialKey KeySpace) Down _ _) = key ' '
handle _ = id

ink, cyan, gold, mint :: Color
ink = makeColorI 9 17 38 255
cyan = makeColorI 104 227 255 255
gold = makeColorI 255 179 90 255
mint = makeColorI 120 255 171 255

caption :: Float -> Float -> Float -> Color -> String -> Picture
caption x y s hue = translate x y . scale s s . color hue . text

draw :: Flight -> Picture
draw f = pictures
  [ stars
  , translate 310 75 $ pictures
      [ color (makeColorI 31 53 94 255) (circleSolid 115)
      , color (makeColorI 57 92 130 255) (circle 115)
      , rotate 22 (scale 1 0.16 (color (greyN 0.48) (circle 172))) ]
  , color (makeColorI 38 48 76 255) $ polygon
      ([(-480,-240)] ++ [(x,-185+12*sin (x/29)+7*cos (x/9)) | x <- [-480,-465..480]] ++ [(480,-240)])
  , translate 0 (-222) $ color ink (rectangleSolid 960 48)
  , color (greyN 0.38) (rectangleWire 900 300)
  , pictures (map (place rock) (obstacles f))
  , place pad (47,0)
  , place ship (position f)
  , caption (-450) 218 0.19 cyan "RELAY   /   07"
  , caption (-450) 178 0.14 white (telemetry f)
  , caption (-450) (-191) 0.11 mint "PAD 42 - 52      LAND AT |vx| <= 1.0   AND   |vy| <= 1.5"
  , caption (-450) (-230) 0.115 white "SPACE  launch / pause       A W D  thrust       R  reset       terminal  help"
  , caption 140 219 0.15 gold (case outcome f of
      Landed -> "CONTACT  /  LANDED"
      Crashed -> "SIGNAL LOST  /  R"
      Flying | paused f -> "HOLD  /  SPACE"
             | otherwise -> "IN FLIGHT")
  ]
  where
    place :: Picture -> App.Flight.Point -> Picture
    place p (x,y) = translate (realToFrac (x-30)*15) (realToFrac (y-10)*15) p
    stars = pictures
      [ translate (fromIntegral (i*193 `mod` 941)-470) (fromIntegral (i*i*13 `mod` 343)-160)
          (color (greyN (if even i then 0.4 else 0.7)) (circleSolid 1))
      | i <- [1..155 :: Int] ]
    pad = pictures [color mint (rectangleSolid 150 5),
      color mint (line [(-75,15),(-75,0),(75,0),(75,15)])]
    rock = pictures [color (makeColorI 120 66 52 255) (polygon rim),
                     color gold (lineLoop rim),color gold (translate 6 4 (circle 4))]
    rim = [(-18,0),(-11,15),(6,17),(17,8),(13,-12),(-4,-17),(-15,-10)]
    ship | outcome f == Crashed = color gold (pictures [thickCircle 11 5, thickCircle 22 2])
         | otherwise = pictures
             [ color mint (line [(-11,-8),(-5,0),(5,0),(11,-8)])
             , color white (polygon [(-7,-4),(0,12),(7,-4)])
             , color ink (translate 0 2 (circleSolid 3)), color cyan (rectangleSolid 12 2) ]

main :: IO ()
main = withMailbox $ \mb -> do
  quit <- newIORef False
  putStrLn instructions
  let terminal = repl @String (endpoint mb) >> atomicWriteIORef quit True
      step _ f = do
        end <- readIORef quit
        if end then exitSuccess else frameStep mb f
  withAsync terminal $ \worker -> do
    link worker
    playIO (InWindow "Relay 07" (960,520) (40,40)) ink 20 initial
      (pure . draw) (\event -> pure . handle event) step
