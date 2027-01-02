-- | Check the wire encoding of the actual IPC client without a compositor.
module Main (main) where

import Control.Concurrent (forkFinally, killThread)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Exception (bracket, throwIO)
import Control.Monad (unless)
import qualified Data.ByteString as B
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import qualified Network.Socket as NS
import qualified Network.Socket.ByteString as NSB
import System.Directory (removeDirectoryRecursive)
import System.Environment (setEnv)
import System.Exit (exitFailure)
import System.FilePath ((</>))
import System.Posix.Temp (mkdtemp)
import System.Timeout (timeout)

import Rivermonad.IPC (runIPCClient)

main :: IO ()
main = bracket (mkdtemp "/tmp/rivermonad-ipc-XXXXXX") removeDirectoryRecursive $ \dir -> do
  -- The test is a separate process, so these changes do not affect a session.
  setEnv "XDG_RUNTIME_DIR" dir
  setEnv "WAYLAND_DISPLAY" "test"
  bracket (NS.socket NS.AF_UNIX NS.Stream NS.defaultProtocol) NS.close $ \listener -> do
    NS.bind listener (NS.SockAddrUnix (dir </> "rivermonad-test.sock"))
    NS.listen listener 1
    ascii <- checkRequest listener "ASCII" "{\"Action\":\"NextLayout\"}"
    unicode <- checkRequest listener "UTF-8" "{\"Action\":{\"FocusWorkspace\":\"Работа 中文 😀\"}}"
    unless (ascii && unicode) exitFailure

checkRequest :: NS.Socket -> String -> String -> IO Bool
checkRequest listener name request = do
  done <- newEmptyMVar
  result <- timeout 5000000 $
    bracket (forkFinally (runIPCClient request) (putMVar done)) killThread $ \_ -> do
      received <- bracket (fst <$> NS.accept listener) NS.close $ \client ->
        readRequest client B.empty
      either throwIO pure =<< takeMVar done
      pure received
  let expected = TE.encodeUtf8 (T.pack (request ++ "\n"))
      ok = result == Just expected
  putStrLn ((if ok then "ok    " else "FAIL  ") ++ name ++ " IPC request encoding")
  unless ok $ putStrLn ("expected " ++ show expected ++ ", got " ++ show result)
  pure ok

readRequest :: NS.Socket -> B.ByteString -> IO B.ByteString
readRequest client acc
  | B.elem 10 acc = pure acc
  | otherwise = do
      chunk <- NSB.recv client 4096
      if B.null chunk then pure acc else readRequest client (acc <> chunk)
