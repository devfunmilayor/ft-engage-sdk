/** Browser helpers the widget uses to keep data small: pictures shrunk on the device, voice as AAC or Opus. */
export interface Shrunk {
  blob: Blob;
  type: string;
  w: number;
  h: number;
  thumb?: string;
}

const toBlob = (canvas: HTMLCanvasElement, q: number) => new Promise<Blob | null>((r) => canvas.toBlob(r, 'image/jpeg', q));

const draw = (img: ImageBitmap, w: number, h: number) => {
  const c = document.createElement('canvas');
  c.width = w;
  c.height = h;
  c.getContext('2d')!.drawImage(img, 0, 0, w, h);
  return c;
};

export const shrinkImage = async (file: Blob): Promise<Shrunk> => {
  const img = await createImageBitmap(file);
  const scale = Math.min(1, 1600 / Math.max(img.width, img.height));
  const w = Math.round(img.width * scale);
  const h = Math.round(img.height * scale);
  const blob = (await toBlob(draw(img, w, h), 0.82)) ?? file;
  const tiny = await toBlob(draw(img, 24, Math.max(1, Math.round((24 * h) / w))), 0.5);
  let thumb: string | undefined;
  if (tiny && tiny.size < 2200) {
    const bytes = new Uint8Array(await tiny.arrayBuffer());
    thumb = btoa(String.fromCharCode(...bytes));
  }
  return { blob, type: blob === file ? file.type : 'image/jpeg', w, h, ...(thumb ? { thumb } : {}) };
};

export interface Voice {
  blob: Blob;
  type: string;
  durationMs: number;
  waveform: number[];
}

const TYPES = ['audio/mp4', 'audio/webm;codecs=opus', 'audio/webm'];

export const bars = (samples: number[], count = 48): number[] => {
  if (!samples.length) return Array(count).fill(4);
  const step = samples.length / count;
  return Array.from({ length: count }, (_, i) => {
    const slice = samples.slice(Math.floor(i * step), Math.max(Math.floor(i * step) + 1, Math.ceil((i + 1) * step)));
    return Math.max(4, Math.min(100, Math.round(Math.max(...slice) * 100)));
  });
};

/** Records a voice note while reporting the live level (0 to 1) for the meter. */
export const recordVoice = async (onLevel: (v: number) => void) => {
  const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
  const type = TYPES.find((t) => MediaRecorder.isTypeSupported(t)) ?? '';
  const rec = type ? new MediaRecorder(stream, { mimeType: type }) : new MediaRecorder(stream);
  const chunks: Blob[] = [];
  const samples: number[] = [];
  rec.ondataavailable = (e) => chunks.push(e.data);
  rec.start(250);
  const audio = new AudioContext();
  const analyser = audio.createAnalyser();
  analyser.fftSize = 512;
  audio.createMediaStreamSource(stream).connect(analyser);
  const buf = new Uint8Array(analyser.fftSize);
  const timer = setInterval(() => {
    analyser.getByteTimeDomainData(buf);
    let sum = 0;
    for (const v of buf) sum += ((v - 128) / 128) ** 2;
    const level = Math.min(1, Math.sqrt(sum / buf.length) * 3.2);
    samples.push(level);
    onLevel(level);
  }, 66);
  const started = Date.now();
  const release = () => {
    clearInterval(timer);
    stream.getTracks().forEach((t) => t.stop());
    void audio.close();
  };
  return {
    stop: () =>
      new Promise<Voice | null>((resolve) => {
        rec.onstop = () => {
          release();
          const ms = Date.now() - started;
          const mime = (type || rec.mimeType).split(';')[0]!;
          resolve(ms < 700 ? null : { blob: new Blob(chunks, { type: mime }), type: mime, durationMs: ms, waveform: bars(samples) });
        };
        rec.stop();
      }),
    cancel: () => {
      if (rec.state === 'recording') rec.stop();
      release();
    },
  };
};
