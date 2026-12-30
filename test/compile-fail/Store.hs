module Store where
import Control.Monad.IO.Class
import Data.Coerce (coerce)
import Data.IORef
import Tilde.Example.World
import Tilde.Example.Wrap ()
import Tilde.Core
import Tilde.Quake

store :: IORef (Cmd Int -> Region () (Either SubmitFailure Int)) -> IO ()
store ref = withServer world0 (pure () :: Client (Cmd :+: Yield) ()) $ \ep ->
  liftIO (writeIORef ref (coerce (submit ep @Int)))
