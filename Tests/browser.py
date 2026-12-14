import subprocess,json,time
proc=subprocess.Popen(["node","Browser.cjs"],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True)
def call(**args):
    print(json.dumps(args),file=proc.stdin,flush=True)
    line = json.loads(proc.stdout.readline())
    assert "error" not in line, line
    return line
def wait_for(prefix):
    for _ in range(16):
        result = call(op="snapshot")
        assert result["host"] in ("chess.com","www.chess.com")
        items=result["controls"]
        hits = [i for i in items if i["label"].startswith(prefix)]
        if hits:
            print("Observed",len(items),"controls:",hits[0],flush=True)
            return hits[0]["ref"]
        time.sleep(.5)
    raise RuntimeError([i["label"] for i in items if i["label"].startswith("button")][:30])
try:
    call(op='open',url='https://www.chess.com/play/online')
    call(op='act',kind='click',ref=wait_for('button 10 min'))
    call(op='act',kind='click',ref=wait_for('button 3 min'))
    wait_for('button 3 min (')
    wait_for('button Start Game')
finally:
    proc.stdin.close()
    proc.wait(timeout=15)
