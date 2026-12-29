{-# OPTIONS_GHC -Wno-orphans #-}
-- Orphans by design: this module is the home of every IO-facing instance so that
-- Repl.Core, Repl.Read, Repl.Print and the DSL stay IO-free.
-- | The real frontend: stdin/stdout instances, plus lifting through StateT
-- so a standalone REPL can run in the server's own stack.
module Repl.IO (DslError (..), throwErr, promptLine) where

import qualified Control.Exception as E
import Control.Monad.State
import Prelude hiding (Read)
import System.IO
import Repl.Core
import Repl.Print
import Repl.Read

-- | A text frontend can choose its own prompt and input type.
promptLine :: String -> IO (Maybe String)
promptLine prompt = do
  putStr prompt
  hFlush stdout
  eof <- isEOF
  if eof then pure Nothing else Just <$> getLine

instance Interp (Raw String) IO where
  interp (Raw k) = promptLine (case k of Fresh -> "> "; Continue -> "... ")

instance Render String cmd => Interp (Print String cmd) IO where
  interp (Print r) = putStrLn (renderResponse (fmap render r))

-- | How a DSL interpreter running over IO signals failure.
newtype DslError = DslError Err
  deriving Show

instance E.Exception DslError where
  displayException (DslError e) = e

throwErr :: MonadIO m => Err -> m a
throwErr = liftIO . E.throwIO . DslError

-- | Exceptions outside SomeAsyncException become values. Ctrl-C and
-- ThreadKilled are rethrown.
instance Try IO where
  try m = E.catch (Right <$> m) $ \se@(E.SomeException e) ->
    case E.fromException se of
      Just (_ :: E.SomeAsyncException) -> E.throwIO se
      Nothing                          -> pure (Left (E.displayException e))

instance Interp (Raw i) m => Interp (Raw i) (StateT s m) where
  interp = lift . interp

instance Interp (Print i cmd) m => Interp (Print i cmd) (StateT s m) where
  interp = lift . interp

-- | State is a value here, so a failure discards the partial update: rollback.
instance Try m => Try (StateT s m) where
  try (StateT f) = StateT $ \s -> try (f s) >>= \case
    Left e        -> pure (Left e, s)
    Right (a, s') -> pure (Right a, s')
