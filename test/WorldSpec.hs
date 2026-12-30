module WorldSpec (tests) where

import Control.Monad.Except
import Control.Monad.State
import qualified Data.Map.Strict as Map
import Data.Proxy
import Check
import Tilde.Example.Wrap
import Tilde.Example.World
import Tilde.Core
import Tilde.Pure

sess :: [String] -> ([Response String String], World)
sess = runSession (Proxy :: Proxy Console) world0

-- After taking the lamp: it leaves the room, enters the bag, and the attempt is counted.
w1 :: World
w1 = world0 { items = Map.insert (0, 0) [] (items world0), bag = ["lamp"], moves = 1 }

-- A second pure server where failure sits *outside* the state: partial effects persist.
newtype KeepM a = KeepM { unKeep :: ExceptT Err (State World) a }
  deriving (Functor, Applicative, Monad)

instance HasWorld KeepM where
  getWorld = KeepM (lift get)
  putWorld = KeepM . lift . put
  failWith = KeepM . throwError

instance Try KeepM where
  try (KeepM m) = KeepM (lift (runExceptT m))

keep :: (Either Err (Either Err ()), World)
keep = runState (runExceptT (unKeep (try (interp (Take "sword"))))) world0

tests :: [IO Bool]
tests =
  [ check "look / take / look / quit"
      ([Answer (describe world0), Answer "took lamp", Answer (describe w1), Bye], w1)
      (sess ["look", "take lamp", "look", ":quit"])
  , check "a backslash continues the command on the next line"
      ([Answer "took lamp", Bye], w1) (sess ["take \\", "lamp", ":quit"])
  , check "unparsable input does not end the session"
      ([Unparsed ["dance"], Answer (describe world0), Bye], world0)
      (sess ["dance", "look", ":quit"])
  , check "a failing command is reported, and rolled back under PureM"
      ([Failed "no sword here", Answer (describe world0), Bye], world0)
      (sess ["take sword", "look", ":quit"])
  , check "EOF ends the session without Bye"
      ([Answer (describe world0)], world0) (sess ["look"])
  , check "the console cannot reach Move: it is not in the exposed vocabulary"
      ([Unparsed ["move N"], Bye], world0) (sess ["move N", ":quit"])
  , check "under KeepM the failed attempt still counts"
      (Right (Left "no sword here"), 1) (fmap moves keep)
  ]
