const fs=require("fs"), path=require("path")
const out=path.resolve(process.env.PRACTICE_OUTPUT || "../build","Chess Practice.app/Contents/Resources")
fs.mkdirSync(out,{recursive:true})
const engine=fs.readFileSync("node_modules/chess.js/dist/esm/chess.js","utf8").split("\nexport {")[0]
const license=fs.readFileSync("node_modules/chess.js/LICENSE","utf8")
const code="/*\n"+license+"\n*/\n"+engine+"\n"+fs.readFileSync("game.js","utf8")
const html=fs.readFileSync("board.html","utf8").replace("/*practice*/",()=>code.replace(/<\/script/gi,"<\\/script"))
fs.writeFileSync(out+"/board.html",html)
