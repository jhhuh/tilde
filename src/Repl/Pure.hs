-- | The abstract REPL: frontend and server share one pure monad.
module Repl.Pure (PureM (..), Sess (..), runPure, runSession) where

import Control.Monad.State
import Data.Proxy
import Prelude hiding (Read)
import Repl.Core
import Repl.Loop
import Repl.Print
import Repl.Read

data Sess i o st = Sess { inputs :: [i], outputs :: [Response i o], server :: st }

-- | Failure sits at the bottom of the stack, so 'try' rolls state back.
newtype PureM i o st a = PureM { unPure :: StateT (Sess i o st) (Either Err) a }
  deriving (Functor, Applicative, Monad)

instance Interp (Raw i) (PureM i o st) where
  interp (Raw _) = PureM $ state $ \s -> case inputs s of
    []       -> (Nothing, s)
    (x : xs) -> (Just x, s { inputs = xs })

instance Render o cmd => Interp (Print i cmd) (PureM i o st) where
  interp (Print r) = PureM $ modify $ \s -> s { outputs = outputs s ++ [fmap render r] }

instance Try (PureM i o st) where
  try (PureM m) = PureM $ StateT $ \s -> Right $ case runStateT m s of
    Left e        -> (Left e, s)
    Right (a, s') -> (Right a, s')

runPure :: st -> [i] -> PureM i o st a -> Either Err (a, Sess i o st)
runPure st is (PureM m) = runStateT m (Sess is [] st)

-- | A whole REPL session as a pure function. The endpoint is 'local'.
runSession :: forall i o st cmd. (Interp cmd (PureM i o st), Parse i cmd, Render o cmd)
           => Proxy cmd -> st -> [i] -> ([Response i o], st)
runSession _ st is =
  case runPure st is (repl @i (local :: Endpoint () cmd (PureM i o st))) of
    Right ((), s) -> (outputs s, server s)
    Left e        -> error ("runSession: failure escaped try: " ++ e)
