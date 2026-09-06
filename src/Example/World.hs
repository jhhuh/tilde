-- | A toy DSL: a tiny world you can walk around in. Written with no REPL in mind.
-- It is given as (a) a vocabulary GADT and (b) an interpreter, which is all the
-- REPL machinery requires (spec §4).
module Example.World
  ( Dir (..), Cmd (..), World (..), world0, describe
  , HasWorld (..)
  ) where

import Control.Monad.State
import Data.List (delete)
import qualified Data.Map.Strict as Map
import Repl.Core
import Repl.IO (throwErr)
import Repl.Pure (PureM (..), Sess (..))

data Dir = N | S | E | W
  deriving (Eq, Show, Read)

-- | (a) The vocabulary.
data Cmd r where
  Move :: Dir -> Cmd ()
  Look :: Cmd String
  Take :: String -> Cmd ()
  Tick :: Cmd Int

data World = World
  { pos   :: (Int, Int)
  , items :: Map.Map (Int, Int) [String]
  , bag   :: [String]
  , time  :: Int
  , moves :: Int
  } deriving (Eq, Show)

world0 :: World
world0 = World
  { pos = (0, 0)
  , items = Map.fromList [((0, 0), ["lamp"]), ((0, 1), ["key"])]
  , bag = [], time = 0, moves = 0 }

step :: Dir -> (Int, Int) -> (Int, Int)
step N (x, y) = (x, y + 1)
step S (x, y) = (x, y - 1)
step E (x, y) = (x + 1, y)
step W (x, y) = (x - 1, y)

here :: World -> [String]
here w = Map.findWithDefault [] (pos w) (items w)

describe :: World -> String
describe w = unwords
  ["at", show (pos w), "t=" ++ show (time w), "here=" ++ show (here w), "bag=" ++ show (bag w)]

-- | What the interpreter needs from whatever monad it runs in.
class Monad m => HasWorld m where
  getWorld :: m World
  putWorld :: World -> m ()
  failWith :: Err -> m a

modifyWorld :: HasWorld m => (World -> World) -> m ()
modifyWorld f = getWorld >>= putWorld . f

-- | (b) The interpreter — the E capability.
instance HasWorld m => Interp Cmd m where
  interp (Move d) = modifyWorld $ \w -> w { pos = step d (pos w), moves = moves w + 1 }
  interp Look     = describe <$> getWorld
  interp (Take it) = do
    modifyWorld $ \w -> w { moves = moves w + 1 }   -- an attempt counts, even if it fails
    w <- getWorld
    if it `elem` here w
      then putWorld w { items = Map.adjust (delete it) (pos w) (items w), bag = it : bag w }
      else failWith ("no " ++ it ++ " here")
  interp Tick = do
    modifyWorld $ \w -> w { time = time w + 1 }
    time <$> getWorld

-- Two homes for the world: the pure harness and a real stack over IO.

instance HasWorld (PureM i o World) where
  getWorld   = PureM (gets world)
  putWorld w = PureM (modify (\s -> s { world = w }))
  failWith   = PureM . lift . Left

instance MonadIO m => HasWorld (StateT World m) where
  getWorld = get
  putWorld = put
  failWith = throwErr
