import { avatarPlate, monogram } from '@/lib/monogram';
import { cn } from '@/utils/cn';

export function Monogram({
  name,
  seed,
  size = 36,
  filled = true,
  className,
}: {
  name: string;
  seed?: string;
  size?: number;
  filled?: boolean;
  className?: string;
}) {
  return (
    <span
      aria-hidden
      className={cn(
        'grid shrink-0 select-none place-items-center rounded-full font-semibold leading-none',
        filled ? 'text-white' : 'bg-wash text-ink',
        className,
      )}
      style={{
        width: size,
        height: size,
        fontSize: size * (size < 34 ? 0.46 : 0.38),
        letterSpacing: '-0.2px',
        background: filled ? `color-mix(in srgb, ${avatarPlate(seed ?? name)}, #fff var(--plate-lift))` : undefined,
        boxShadow: `inset 0 0 0 0.5px ${filled ? 'var(--plate-edge)' : 'var(--line)'}`,
      }}
    >
      {monogram(name)}
    </span>
  );
}

/** 双圈圆标：有新文章时外圈是墨色，并点一颗红点 */
export function SourceRing({
  name,
  seed,
  size = 58,
  unread = false,
}: {
  name: string;
  seed: string;
  size?: number;
  unread?: boolean;
}) {
  return (
    <span
      className="relative inline-block shrink-0 rounded-full transition-colors duration-700"
      style={{ padding: size >= 52 ? 3 : 2.5, border: `1.6px solid ${unread ? 'var(--ink)' : 'var(--ring)'}` }}
    >
      <Monogram name={name} seed={seed} size={size} />
      <span
        className="absolute right-0 top-0 size-[13px] rounded-full border-2 border-canvas bg-badge transition duration-500"
        style={{ opacity: unread ? 1 : 0, transform: unread ? 'none' : 'scale(0.4)' }}
      />
    </span>
  );
}
