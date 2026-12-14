const child=require("node:child_process")
child.execFileSync("bash",["build.sh","--test"],{stdio:"inherit"})
child.execFileSync("../build/test-run/Chess Practice.app/Contents/MacOS/ChessPractice",["--self-test",require("node:path").resolve("../build/chess.png")],{stdio:"inherit",timeout:32000})
