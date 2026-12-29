module Main (main) where

import Check
import qualified CoreSpec
import qualified ReadSpec
import qualified LoopSpec
import qualified IOSpec
import qualified WorldSpec
import qualified QuakeSpec
import qualified PracticalSpec
import qualified FlightSpec
import qualified HttpSpec
import qualified SignalSpec

main :: IO ()
main = runTests (concat
  [ CoreSpec.tests, ReadSpec.tests, LoopSpec.tests, IOSpec.tests, WorldSpec.tests
  , QuakeSpec.tests, PracticalSpec.tests, FlightSpec.tests, HttpSpec.tests, SignalSpec.tests
  ])
