module Retag where
import Data.Coerce (coerce)
import Example.World
import Example.Wrap ()
import Repl.Core
import Repl.Quake

escape :: IO (Region other (Either SubmitFailure Int))
escape = withServer world0 (pure ()) $ \ep -> pure (coerce (submit ep Tick))
