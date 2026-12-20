import { Buffer } from 'buffer';

// jpeg-js and a few other pure-JS codecs expect a global Buffer.
const g = globalThis as unknown as { Buffer?: typeof Buffer };
if (!g.Buffer) {
  g.Buffer = Buffer;
}
