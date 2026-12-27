/**
 * 一场十二分钟的雨，用 WebAudio 现场合成。
 * 每一条曲线都和文稿里的那句话对得上：跳到“很远的一声雷”，就真的会打雷。
 */

type Curve = [time: number, value: number][];

const WIND: Curve = [[0, 0.55], [90, 0.42], [160, 0.2], [440, 0.3], [560, 0.12], [690, 0.1], [694, 0.02], [740, 0.02]];
const RAIN: Curve = [[0, 0], [104, 0], [114, 0.02], [160, 0.2], [250, 0.48], [336, 0.58], [440, 1], [505, 0.94], [548, 0.34], [620, 0.05], [690, 0.02], [740, 0]];
const EAVES: Curve = [[0, 0], [108, 0], [111, 0.03], [160, 0.12], [246, 0.2], [262, 0.6], [545, 0.75], [640, 0.42], [690, 0.26], [694, 0.05], [740, 0.02]];
const INSECTS: Curve = [[0, 0], [604, 0], [628, 0.55], [689, 0.6], [694, 0.1], [740, 0.06]];

const THUNDER_AT = 337;
const CAR_AT = 49;

function read(curve: Curve, t: number) {
  if (t <= curve[0][0]) return curve[0][1];
  for (let i = 1; i < curve.length; i++) {
    const [t1, v1] = curve[i];
    if (t <= t1) {
      const [t0, v0] = curve[i - 1];
      return v0 + (v1 - v0) * ((t - t0) / (t1 - t0));
    }
  }
  return curve[curve.length - 1][1];
}

const bump = (t: number, at: number, width: number) => Math.exp(-((t - at) ** 2) / (2 * width ** 2));

/** 某一刻有多响，0–1，用来画那一排刻度 */
export function loudness(t: number) {
  return Math.min(
    1,
    0.07 +
      read(WIND, t) * 0.24 +
      read(RAIN, t) * 0.62 +
      read(EAVES, t) * 0.14 +
      read(INSECTS, t) * 0.2 +
      bump(t, THUNDER_AT + 5, 5) * 0.34 +
      bump(t, CAR_AT + 5, 7) * 0.24,
  );
}

function pinkNoise(ctx: AudioContext, seconds: number) {
  const buffer = ctx.createBuffer(2, ctx.sampleRate * seconds, ctx.sampleRate);
  for (let ch = 0; ch < 2; ch++) {
    const out = buffer.getChannelData(ch);
    let b0 = 0, b1 = 0, b2 = 0;
    for (let i = 0; i < out.length; i++) {
      const white = Math.random() * 2 - 1;
      b0 = 0.99765 * b0 + white * 0.099046;
      b1 = 0.963 * b1 + white * 0.2965164;
      b2 = 0.57 * b2 + white * 1.0526913;
      out[i] = (b0 + b1 + b2 + white * 0.1848) * 0.12;
    }
  }
  return buffer;
}

type Voices = { master: GainNode; wind: GainNode; hiss: GainNode; body: GainNode; insects: GainNode };

export class Rain {
  private ctx: AudioContext | null = null;
  private v!: Voices;
  private noise!: AudioBuffer;
  private dripTimer = 0;
  private sleepTimer = 0;
  private t = 0;

  private boot() {
    const ctx = new AudioContext();
    this.ctx = ctx;
    this.noise = pinkNoise(ctx, 6);

    const master = ctx.createGain();
    master.gain.value = 0;
    const limiter = ctx.createDynamicsCompressor();
    master.connect(limiter).connect(ctx.destination);

    const channel = (build: (src: AudioNode) => AudioNode, offset: number) => {
      const src = ctx.createBufferSource();
      src.buffer = this.noise;
      src.loop = true;
      const gain = ctx.createGain();
      gain.gain.value = 0;
      build(src).connect(gain).connect(master);
      src.start(0, offset);
      return gain;
    };
    const filter = (type: BiquadFilterType, freq: number, q = 0.7) => {
      const f = ctx.createBiquadFilter();
      f.type = type;
      f.frequency.value = freq;
      f.Q.value = q;
      return f;
    };

    const windBand = filter('bandpass', 320, 0.6);
    const sway = ctx.createOscillator();
    const swayDepth = ctx.createGain();
    sway.frequency.value = 0.07;
    swayDepth.gain.value = 140;
    sway.connect(swayDepth).connect(windBand.frequency);
    sway.start();

    const wind = channel((s) => s.connect(windBand), 0);
    const hiss = channel((s) => s.connect(filter('highpass', 900)).connect(filter('lowpass', 7200)), 1.7);
    const body = channel((s) => s.connect(filter('lowpass', 520)), 3.1);

    const insects = ctx.createGain();
    insects.gain.value = 0;
    for (const [freq, rate] of [[4180, 17], [4620, 21]]) {
      const osc = ctx.createOscillator();
      const chirp = ctx.createGain();
      const lfo = ctx.createOscillator();
      const depth = ctx.createGain();
      osc.frequency.value = freq;
      chirp.gain.value = 0.5;
      lfo.type = 'square';
      lfo.frequency.value = rate;
      depth.gain.value = 0.5;
      lfo.connect(depth).connect(chirp.gain);
      osc.connect(chirp).connect(insects);
      osc.start();
      lfo.start();
    }
    insects.connect(master);

    this.v = { master, wind, hiss, body, insects };
  }

  play(t: number) {
    if (!this.ctx) this.boot();
    const ctx = this.ctx!;
    window.clearTimeout(this.sleepTimer);
    void ctx.resume();
    this.t = t;
    this.mix(0.08);
    this.v.master.gain.setTargetAtTime(1.25, ctx.currentTime, 0.4);
    window.clearInterval(this.dripTimer);
    this.dripTimer = window.setInterval(() => this.drip(), 120);
  }

  pause() {
    if (!this.ctx) return;
    const ctx = this.ctx;
    this.v.master.gain.setTargetAtTime(0, ctx.currentTime, 0.22);
    window.clearInterval(this.dripTimer);
    window.clearTimeout(this.sleepTimer);
    this.sleepTimer = window.setTimeout(() => void ctx.suspend(), 1200);
  }

  /** 时间走到 t；jumped 表示是跳过来的 */
  tick(t: number, jumped = false) {
    const from = this.t;
    this.t = t;
    if (!this.ctx) return;
    this.mix(jumped ? 0.25 : 0.6);
    const reaches = (at: number) => (jumped ? t >= at - 2 && t < at + 4 : from < at && t >= at);
    if (reaches(THUNDER_AT)) this.swell(105, 0.9, 7, 2.4);
    if (reaches(CAR_AT)) this.swell(420, 4, 5, 0.42);
  }

  private mix(tau: number) {
    const now = this.ctx!.currentTime;
    const rain = read(RAIN, this.t);
    this.v.wind.gain.setTargetAtTime(read(WIND, this.t) * 0.5, now, tau);
    this.v.hiss.gain.setTargetAtTime(rain * 0.34, now, tau);
    this.v.body.gain.setTargetAtTime(rain * rain * 0.5, now, tau);
    this.v.insects.gain.setTargetAtTime(read(INSECTS, this.t) * 0.012, now, tau);
  }

  /** 屋檐的滴水：密度跟着曲线走 */
  private drip() {
    const ctx = this.ctx!;
    const level = read(EAVES, this.t);
    if (Math.random() > level * 1.1) return;
    const now = ctx.currentTime + Math.random() * 0.1;
    const freq = 560 + Math.random() * 1300;
    const osc = ctx.createOscillator();
    const gain = ctx.createGain();
    const pan = ctx.createStereoPanner();
    osc.frequency.setValueAtTime(freq * 1.5, now);
    osc.frequency.exponentialRampToValueAtTime(freq, now + 0.03);
    gain.gain.setValueAtTime(0, now);
    gain.gain.linearRampToValueAtTime(0.02 + Math.random() * 0.035, now + 0.004);
    gain.gain.exponentialRampToValueAtTime(0.0001, now + 0.1 + Math.random() * 0.1);
    pan.pan.value = Math.random() * 1.4 - 0.7;
    osc.connect(gain).connect(pan).connect(this.v.master);
    osc.start(now);
    osc.stop(now + 0.25);
  }

  /** 雷、车：一段低频噪声，慢慢来，慢慢走 */
  private swell(cutoff: number, attack: number, release: number, level: number) {
    const ctx = this.ctx!;
    const now = ctx.currentTime + 0.1;
    const src = ctx.createBufferSource();
    src.buffer = this.noise;
    src.loop = true;
    const low = ctx.createBiquadFilter();
    low.type = 'lowpass';
    low.frequency.value = cutoff;
    const gain = ctx.createGain();
    gain.gain.setValueAtTime(0, now);
    gain.gain.linearRampToValueAtTime(level, now + attack);
    gain.gain.setTargetAtTime(0, now + attack, release / 3);
    src.connect(low).connect(gain).connect(this.v.master);
    src.start(now);
    src.stop(now + attack + release * 1.6);
  }
}
