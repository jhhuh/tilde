-- | P: emit what happened to one unit of input.
module Repl.Print (Print (..), Render (..), renderResponse) where

import Repl.Core

-- | Render a command's response into the output alphabet @o@.
-- The only place the existential response type inside 'Resp' is eliminated.
class Render o cmd where
  render :: Resp cmd -> o

data Print i cmd r where
  Print :: Response i (Resp cmd) -> Print i cmd ()

-- | Default textual layout of a whole 'Response', for String frontends.
renderResponse :: Response String String -> String
renderResponse (Answer o)    = o
renderResponse (Unparsed ls) = "?? " ++ unwords ls
renderResponse (Failed e)    = "error: " ++ e
renderResponse Bye           = "bye"
