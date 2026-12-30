module App.Brick (main, Panel (..), initialPanel, update, board) where

import Brick
import Brick.BChan
import Brick.Widgets.Border
import Brick.Widgets.Center (center)
import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (race_)
import Control.Monad (forever, void)
import Control.Monad.IO.Class (liftIO)
import qualified Graphics.Vty as V
import Graphics.Vty.CrossPlatform (mkVty)
import App.Flight
import Tilde.Core (Response (Bye))
import Tilde.Print (renderResponse)

data Panel = Panel { flight :: Flight, prompt :: Maybe String, message :: String }

initialPanel :: Panel
initialPanel = Panel initial Nothing "Land on = at |vx| <= 1 and |vy| <= 1.5"

-- One producer, one consumer, at most one outstanding tick.
update :: Panel -> BrickEvent () () -> IO (Maybe Panel)
update s event = case (prompt s,event) of
  (_, AppEvent ()) -> keep s { flight = tick (flight s) }
  (Just _, VtyEvent (V.EvKey V.KEsc [])) -> keep s { prompt = Nothing }
  (Just buf, VtyEvent (V.EvKey V.KEnter [])) -> do
    (msg,f) <- enter buf (flight s)
    case msg of
      Bye -> pure Nothing
      _ -> keep (Panel f Nothing (renderResponse msg))
  (Just buf, VtyEvent (V.EvKey V.KBS [])) -> keep s { prompt = Just (take (length buf-1) buf) }
  (Just buf, VtyEvent (V.EvKey (V.KChar c) [])) -> keep s { prompt = Just (take 120 (buf ++ [c])) }
  (Nothing, VtyEvent (V.EvKey (V.KChar ':') [])) -> keep s { prompt = Just "" }
  (Nothing, VtyEvent (V.EvKey (V.KChar 'q') [])) -> pure Nothing
  (Nothing, VtyEvent (V.EvKey (V.KChar c) [])) -> keep s { flight = key c (flight s) }
  _ -> keep s
  where keep = pure . Just

board :: Flight -> [String]
board f = [[cell x y | x <- [0..60]] | y <- [20,18..0]]
  where
    (px,py) = position f
    cell :: Int -> Int -> Char
    cell x y
      | round px == x && round (py/2) * 2 == y = if outcome f == Crashed then 'X' else 'A'
      | any (hit (fromIntegral x,fromIntegral y)) (obstacles f) = 'O'
      | y == 0 = if onPad (fromIntegral x) then '=' else '_'
      | (x*37+y*13) `mod` 53 == 1 = '.'
      | otherwise = ' '

draw :: Panel -> [Widget ()]
draw s = [center $ hLimit 67 $ vBox
  [ withAttr (attrName "title") (str "RELAY 07   /   TERMINAL LANDER")
  , str (telemetry (flight s))
  , border (vBox (map (hBox . map pixel) (board (flight s))))
  , str "SPACE launch/pause   A W D thrust   R reset   : console   Q quit"
  , strWrap (message s)
  , withAttr (attrName "title") (str (maybe ": type help in the console" (\buf -> "> " ++ buf ++ "_") (prompt s)))
  ]]
  where
    pixel c = withAttr (case c of
      'A' -> (attrName "title")
      '=' -> (attrName "pad")
      'O' -> (attrName "rock")
      'X' -> (attrName "rock")
      _ -> (attrName "sky")) (str [c])

app :: App Panel () ()
app = App draw neverShowCursor handle (pure ()) (const palette)
  where
    handle event = get >>= liftIO . flip update event >>= maybe halt put
    palette = attrMap V.defAttr
      [ ((attrName "title"), V.withStyle (fg V.brightCyan) V.bold)
      , ((attrName "pad"), fg V.brightGreen), ((attrName "rock"), fg V.brightYellow), ((attrName "sky"), fg V.blue) ]

main :: IO ()
main = do
  chan <- newBChan 1
  let build = mkVty V.defaultConfig
      clock = forever (threadDelay 50000 >> void (writeBChanNonBlocking chan ()))
  vty <- build
  race_ clock (customMain vty build (Just chan) app initialPanel)
