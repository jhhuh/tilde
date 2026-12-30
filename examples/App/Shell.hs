-- | A second application of 'repl' for the watcher's local operator.
module App.Shell (shell) where

import Control.Monad (unless)
import Tilde.Core
import Tilde.IO (promptLine, throwErr)
import Tilde.Loop (repl)
import Tilde.Print (Print (..))
import Tilde.Read
import System.Exit (ExitCode (..))
import System.IO (hIsTerminalDevice, stdin)
import System.Process (CreateProcess (..), StdStream (NoStream), proc, waitForProcess, withCreateProcess)

newtype Input = Input String

data Script r where
  Run :: String -> Script ExitCode

instance Interp (Raw Input) IO where
  interp (Raw _) = fmap Input <$> promptLine "watch$ "

-- Only the exit commands belong to us. Leave quotes and whitespace to sh.
instance Parse Input Script where
  parse [Input line] = case words line of
    ["exit"] -> QuitCmd
    [":quit"] -> QuitCmd
    _ -> Complete (Some (Run line))
  parse _ = Invalid

-- The child writes directly to the terminal. Report failures without
-- returning to the outer console or printing a second copy of stdout.
instance Interp (Print Input Script) IO where
  interp (Print response) = case response of
    Answer (Resp (Run _) ExitSuccess) -> pure ()
    Answer (Resp (Run _) (ExitFailure n)) -> putStrLn ("error: shell exit " ++ show n)
    Failed message -> putStrLn ("error: " ++ message)
    Unparsed _ -> putStrLn "expected one line"
    Bye -> pure ()

commands :: FilePath -> Endpoint () Script IO
commands root = Endpoint $ \(Run line) -> do
  let child = (proc "sh" ["-c", line])
        { cwd = Just root, std_in = NoStream }
  result <- try $ withCreateProcess child $
    \_ _ _ handle -> waitForProcess handle
  pure (either (Left . CommandError) Right result)

shell :: FilePath -> IO ()
shell root = do
  terminal <- hIsTerminalDevice stdin
  unless terminal (throwErr ":shell requires a terminal")
  putStrLn ("Shell in " ++ root
    ++ " | fresh sh per line | exit or :quit to return")
  repl @Input (commands root)
