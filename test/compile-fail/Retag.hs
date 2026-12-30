module Retag where
import Data.Coerce (coerce)
import Tilde.Example.World
import Tilde.Example.Wrap ()
import Tilde.Core
import Tilde.Quake

escape :: IO (Region other (Either SubmitFailure Int))
escape = withServer world0 (pure ()) $ \ep -> pure (coerce (submit ep Tick))
