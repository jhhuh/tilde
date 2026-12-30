-- | Relay 07. One fixed 50 ms step per tick. Distances in metres, speeds in m/s.
module App.Flight
  ( Flight (..), Outcome (..), Point, initial, tick, advance, key, hit, onPad
  , FlightCmd (..), Edit (..), instructions, telemetry, enter ) where

import Control.Monad.State
import Data.List (intercalate)
import Text.Printf (printf)
import Text.Read (readMaybe)
import App.Console (readBounded)
import Tilde.Core
import Tilde.IO (throwErr)
import Tilde.Loop
import Tilde.Print
import Tilde.Read

type Point = (Double,Double)
data Outcome = Flying | Landed | Crashed deriving (Eq, Show)
data Flight = Flight
  { position :: !Point, velocity :: !Point, gravity :: !Double
  , obstacles :: [Point], fuel :: !Int, frame :: !Int
  , paused :: !Bool, outcome :: !Outcome } deriving (Eq, Show)

initial :: Flight
initial = Flight (10,17) (2,0) 0.4 [(20,12),(34,6),(44,14)] 50 0 True Flying

hit :: Point -> Point -> Bool
hit (x,y) (u,v) = (x-u)^(2::Int) + (y-v)^(2::Int) <= 1.5^ (2::Int)

onPad :: Double -> Bool
onPad x = x >= 42 && x <= 52

tick :: Flight -> Flight
tick f | paused f = f
       | otherwise = advance f

advance :: Flight -> Flight
advance f | outcome f /= Flying = f
          | otherwise = f { position = (x',max 0 y'), velocity = (u,v')
                          , outcome = result, frame = frame f + 1 }
  where
    (x,y) = position f
    (u,v) = velocity f
    dt = 0.05
    v' = v - gravity f * dt
    x' = x + u * dt
    y' = y + (v+v') * dt / 2
    result
      | x' < 0 || x' > 60 || y' > 20 || any (hit (x',y')) (obstacles f) = Crashed
      | y' > 0 = Flying
      | onPad x' && abs u <= 1 && abs v' <= 1.5 = Landed
      | otherwise = Crashed

key :: Char -> Flight -> Flight
key 'r' _ = initial
key ' ' f = f { paused = not (paused f) }
key k f
  | paused f || outcome f /= Flying || fuel f <= 0 = f
  | otherwise = case k of
      'a' -> fire (-0.5) 0
      'd' -> fire 0.5 0
      'w' -> fire 0 0.8
      _ -> f
  where
    (u,v) = velocity f
    fire du dv = f { velocity = (u+du,v+dv), fuel = fuel f - 1 }

telemetry :: Flight -> String
telemetry f = printf "%s  #%d  x%.1f y%.1f  vx%.1f vy%.1f  g%.2f  fuel %d"
  mode (frame f) x y u v (gravity f) (fuel f)
  where
    (x,y) = position f
    (u,v) = velocity f
    mode | paused f && outcome f == Flying = "Paused"
         | otherwise = show (outcome f)

data Edit = Gravity Double | Velocity Double Double | Pause Bool | StepN Int | Spawn | Reset

data FlightCmd r where
  Status :: FlightCmd Flight
  Change :: Edit -> FlightCmd ()
  Help :: FlightCmd String

instructions :: String
instructions = "status | gravity G | velocity X Y | pause | step [N] | spawn obstacle | reset | resume | help | :quit"

instance Parse String FlightCmd where
  parse ls = case words (unwords ls) of
    ["status"] -> Complete (Some Status)
    ["help"] -> Complete (Some Help)
    ["gravity",g] | Just a <- readMaybe g -> edit (Gravity a)
    ["velocity",x,y] | Just u <- readMaybe x, Just v <- readMaybe y -> edit (Velocity u v)
    ["pause"] -> edit (Pause True)
    ["resume"] -> edit (Pause False)
    ["step"] -> edit (StepN 1)
    ["step",n] | Just count <- readBounded n -> edit (StepN count)
    ["spawn","obstacle"] -> edit Spawn
    ["reset"] -> edit Reset
    [":quit"] -> QuitCmd
    _ -> Invalid
    where edit = Complete . Some . Change

instance Interp FlightCmd (StateT Flight IO) where
  interp Status = get
  interp Help = pure instructions
  interp (Change edit) = do
    f <- get
    case edit of
      Gravity g | g >= 0 && g <= 5 -> put f { gravity = g }
                | otherwise -> throwErr "gravity must be 0..5"
      Velocity u v | abs u <= 10 && abs v <= 10 -> put f { velocity = (u,v) }
                   | otherwise -> throwErr "speed components must be -10..10"
      Pause b -> put f { paused = b }
      StepN n | not (paused f) -> throwErr "pause before stepping"
              | n < 1 || n > 1000 -> throwErr "step must be 1..1000"
              | otherwise -> put $! iterate advance f !! n
      Spawn -> case drop (length (obstacles f) - 3) [(27,16),(53,8),(11,5),(38,10),(5,10)] of
        [] -> throwErr "obstacle limit"
        p:_ -> put f { obstacles = obstacles f ++ [p] }
      Reset -> put initial

instance Render String FlightCmd where
  render (Resp Status f) = telemetry f ++ "\nrocks " ++ intercalate " " (map show (obstacles f))
  render (Resp (Change _) ()) = "ok"
  render (Resp Help msg) = msg

-- | Brick already owns a complete line. No read from stdin or wait on a queue.
enter :: String -> Flight -> IO (Response String String,Flight)
enter line = runStateT $ do
  let input = case parse [line] of
        Complete cmd -> Parsed cmd
        QuitCmd -> QuitRead
        _ -> NoParse [line]
  reply <- runCommand (local :: Endpoint () FlightCmd (StateT Flight IO)) input
  pure (maybe Bye (fmap render) reply)
