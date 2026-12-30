# Same open-loop load for every version: warm-up, then N requests at a fixed rate with one virtual key.
# CPU is the proxy container's own cgroup counter (usage_usec) read just before and just after the measured part.
import asyncio, httpx, time, sys, subprocess, statistics
key, rate, n = sys.argv[1], float(sys.argv[2]), int(sys.argv[3])
def cpu_us():
    out = subprocess.run(["docker", "exec", "proxy", "cat", "/sys/fs/cgroup/cpu.stat"], capture_output=True, text=True).stdout
    return int(next(l.split()[1] for l in out.splitlines() if l.startswith("usage_usec")))
async def main():
    lat = []; bad = 0
    async with httpx.AsyncClient(timeout=60, headers={"Authorization": f"Bearer {key}"}) as c:
        async def one():
            nonlocal bad
            t = time.perf_counter()
            r = await c.post("http://127.0.0.1:4000/v1/chat/completions", json={"model": "m", "messages": [{"role": "user", "content": "hi"}]})
            lat.append((time.perf_counter() - t) * 1000); bad += r.status_code != 200
            if r.status_code != 200 and bad == 1: print("first error", r.status_code, r.text[:200], file=sys.stderr)
        async def run(k):
            s = time.perf_counter(); ts = []
            for i in range(k):
                d = s + i / rate - time.perf_counter()
                if d > 0: await asyncio.sleep(d)
                ts.append(asyncio.create_task(one()))
            await asyncio.gather(*ts)
        await run(150); lat.clear(); bad = 0
        a = cpu_us(); await run(n); b = cpu_us()
    lat.sort()
    print(f"{(b-a)/1000/n:.2f}\t{lat[n//2]:.1f}\t{lat[int(n*.95)]:.1f}\t{bad}")
asyncio.run(main())
