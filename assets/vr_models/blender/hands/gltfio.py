import json, base64, struct
import numpy as np

COMP = {5126: np.float32, 5123: np.uint16, 5125: np.uint32, 5121: np.uint8}
NCOMP = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


class Gltf:
    def __init__(self, path):
        self.path = path
        self.j = json.load(open(path))
        uri = self.j["buffers"][0]["uri"]
        self.prefix, b64 = uri.split(",", 1)
        self.buf = bytearray(base64.b64decode(b64))

    def acc(self, i):
        a = self.j["accessors"][i]
        bv = self.j["bufferViews"][a["bufferView"]]
        off = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
        dt = COMP[a["componentType"]]
        n = NCOMP[a["type"]]
        assert bv.get("byteStride", 0) in (0, np.dtype(dt).itemsize * n)
        arr = np.frombuffer(bytes(self.buf[off:off + a["count"] * n * np.dtype(dt).itemsize]), dtype=dt).reshape(a["count"], n)
        return arr.copy()

    def write_acc(self, i, data):
        a = self.j["accessors"][i]
        bv = self.j["bufferViews"][a["bufferView"]]
        off = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
        raw = np.ascontiguousarray(data, dtype=COMP[a["componentType"]]).tobytes()
        self.buf[off:off + len(raw)] = raw
        if "min" in a:
            a["min"] = [float(x) for x in data.min(0)]
            a["max"] = [float(x) for x in data.max(0)]

    def node_world(self):
        nodes = self.j["nodes"]
        parent = {}
        for i, n in enumerate(nodes):
            for c in n.get("children", []):
                parent[c] = i

        def local(n):
            t = np.array(n.get("translation", [0, 0, 0]))
            x, y, z, w = n.get("rotation", [0, 0, 0, 1])
            s = np.array(n.get("scale", [1, 1, 1]))
            r = np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                          [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                          [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])
            m = np.eye(4)
            m[:3, :3] = r * s
            m[:3, 3] = t
            return m

        out = {}

        def world(i):
            if i in out:
                return out[i]
            m = local(nodes[i])
            if i in parent:
                m = world(parent[i]) @ m
            out[i] = m
            return m

        return {nodes[i].get("name"): world(i) for i in range(len(nodes))}

    def save(self, path):
        self.j["buffers"][0]["uri"] = self.prefix + "," + base64.b64encode(bytes(self.buf)).decode()
        self.j["buffers"][0]["byteLength"] = len(self.buf)
        with open(path, "w", newline="\n") as f:
            json.dump(self.j, f, indent=4, separators=(",", " : "))
