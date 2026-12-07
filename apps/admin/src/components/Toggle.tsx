interface Props {
  checked: boolean;
  onChange: (next: boolean) => void;
  disabled?: boolean;
  title?: string;
  /** 'md' is the gold settings switch, 'sm' the green table switch. */
  size?: 'sm' | 'md';
}

/** On/off switch in the panel's style; the knob slides the right way in RTL too. */
export default function Toggle({ checked, onChange, disabled, title, size = 'sm' }: Props) {
  const md = size === 'md';
  const on = md ? 'bg-[#D4AF37]' : 'bg-green-500';
  const knobOn = md ? 'translate-x-6 rtl:-translate-x-6' : 'translate-x-5 rtl:-translate-x-5';
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      title={title}
      disabled={disabled}
      onClick={() => onChange(!checked)}
      className={`${md ? 'w-12 h-6' : 'w-10 h-5'} rounded-full transition-colors shrink-0 disabled:opacity-50 disabled:cursor-not-allowed ${checked ? on : 'bg-gray-600'}`}
    >
      <span
        className={`block ${md ? 'w-5 h-5' : 'w-4 h-4'} bg-white rounded-full transform transition-transform ${
          checked ? knobOn : 'translate-x-0.5 rtl:-translate-x-0.5'
        }`}
      />
    </button>
  );
}
