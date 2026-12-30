module FlightSpec (tests) where

import Brick (BrickEvent (..))
import qualified Graphics.Vty as V
import qualified Graphics.Gloss.Interface.IO.Game as G
import Control.Concurrent.STM (atomically)
import Control.Monad (foldM)
import Data.List (isInfixOf)
import App.Flight
import qualified App.Brick as B
import qualified App.Gloss as GL
import Tilde.Mailbox
import Tilde.Core (Response (Failed))
import Check

type Event = BrickEvent () ()

press :: V.Key -> Event
press k = VtyEvent (V.EvKey k [])

line :: String -> [Event]
line s = map (press . V.KChar) (':':s) ++ [press V.KEnter]

panel :: [Event] -> IO B.Panel
panel = foldM (\s e -> B.update s e >>= maybe (fail "unexpected quit") pure) B.initialPanel

tests :: [IO Bool]
tests =
  [ let at x v = outcome (advance initial { position = (x,0.01), velocity = (0,v) })
        rock = outcome (advance initial { position = (20,12) })
    in check "touchdown needs a pad, low speed and clearance"
         [Landed,Crashed,Crashed,Crashed] [at 45 (-1),at 30 (-1),at 45 (-2),rock]
  , withMailbox $ \mb -> do
      reply <- atomically (enqueue mb (Change (Velocity 2 (-1))))
      stepped <- atomically (enqueue mb (Change (StepN 10)))
      inspected <- atomically (enqueue mb Status)
      f <- GL.frameStep mb initial
      r <- atomically ((,,) <$> reply <*> stepped <*> inspected)
      p <- panel (concatMap line ["velocity 2 -1","step 10","status"])
      let expected = iterate advance initial { velocity = (2,-1) } !! 10
      check "paused Gloss mailbox and Brick editor follow the same ten frames"
        (expected,expected,(Right (),Right (),Right expected),True,True)
        (f,B.flight p,r,"#10" `isInfixOf` B.message p,any ('A' `elem`) (B.board f))
  , do p <- panel [press (V.KChar ' '),press (V.KChar ':'),press (V.KChar 'w'),AppEvent ()]
       check "Brick prompt buffers thrust key while the simulation keeps ticking"
         (Just "w",1,50) (B.prompt p,frame (B.flight p),fuel (B.flight p))
  , do let event = G.EventKey (G.Char 'w') G.Down (G.Modifiers G.Up G.Up G.Up) (0,0)
       check "Gloss thrust event reaches the shared simulation" 49
         (fuel (GL.handle event initial { paused = False }))
  , do (msg,unchanged) <- enter "gravity NaN" initial
       (_,rock) <- enter "spawn obstacle" initial
       (_,reset) <- enter "reset" rock
       (bad,_) <- enter "step 0" rock
       (_,g) <- enter "gravity 0.8" initial
       (_,running) <- enter "resume" g
       (_,still) <- enter "pause" running
       check "finite physics, spawn, reset, bounded steps, pause and resume"
         (Failed "gravity must be 0..5",initial,4,initial,Failed "step must be 1..1000",0.8,False,True)
         (msg,unchanged,length (obstacles rock),reset,bad,gravity g,paused running,paused still)
  , let coast n f = iterate tick f !! n
        burn k n f = iterate (key k) f !! n
        -- Counter gravity while crossing the rocks. Stop over the pad,
        -- fall for eight seconds, then brake before touchdown.
        cross f = coast 20 (key 'w' (coast 20 f))
        above = coast 10 (iterate cross (key ' ' initial) !! 9)
        falling = coast 160 (burn 'a' 4 above)
        landed = coast 80 (burn 'w' 4 falling)
    in check "a full flight can land using only pilot keys" (Landed,33)
         (outcome landed,fuel landed)
  ]
