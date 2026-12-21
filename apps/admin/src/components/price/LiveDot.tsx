/** A pulsing green dot: this number is following the market right now. Grey while it is not. */
export default function LiveDot({ on = true, className = '' }: { on?: boolean; className?: string }) {
  if (!on) return <span className={`inline-block w-2 h-2 shrink-0 rounded-full bg-gray-500 ${className}`} aria-hidden />;
  return (
    <span className={`relative inline-flex w-2 h-2 shrink-0 ${className}`} aria-hidden>
      <span className="absolute inset-0 rounded-full bg-green-400 opacity-60 animate-ping motion-reduce:hidden" />
      <span className="relative w-2 h-2 rounded-full bg-green-500" />
    </span>
  );
}
