import { type ReactNode, useEffect, useState } from "react";

export function Group({ title, children }: { title: string; children: ReactNode }) {
  return (
    <section className="group">
      <h2>{title}</h2>
      <div className="rows">{children}</div>
    </section>
  );
}

interface CheckRowProps {
  label: string;
  checked: boolean;
  disabled?: boolean;
  onChange(checked: boolean): void;
}

export function CheckRow({ label, checked, disabled = false, onChange }: CheckRowProps) {
  return (
    <label className="row">
      <span>{label}</span>
      <input type="checkbox" checked={checked} disabled={disabled} onChange={(event) => onChange(event.target.checked)} />
    </label>
  );
}

interface RangeRowProps {
  label: string;
  value: number;
  min: number;
  max: number;
  onChange(value: number): void;
}

export function RangeRow({ label, value, min, max, onChange }: RangeRowProps) {
  // The host's value lags behind the thumb, so the thumb shows what the user
  // chose until they let go and the host has caught up.
  const [draft, setDraft] = useState<number | null>(null);
  const [held, setHeld] = useState(false);
  useEffect(() => {
    if (held || draft === null) return;
    if (draft === value) return setDraft(null);
    // Refused or lost: after a moment, show what the host has.
    const timer = setTimeout(() => setDraft(null), 1000);
    return () => clearTimeout(timer);
  }, [held, draft, value]);
  const hold = () => setHeld(true);
  const release = () => setHeld(false);

  return (
    <label className="row">
      <span>{label}</span>
      <input
        type="range"
        min={min}
        max={max}
        value={draft ?? value}
        onPointerDown={hold}
        onPointerUp={release}
        onPointerCancel={release}
        onKeyDown={hold}
        onKeyUp={release}
        onBlur={release}
        onChange={(event) => {
          setDraft(event.target.valueAsNumber);
          onChange(event.target.valueAsNumber);
        }}
      />
    </label>
  );
}

interface SelectRowProps<T extends string> {
  label: string;
  value: T;
  options: readonly { value: T; label: string }[];
  disabled?: boolean;
  onChange(value: T): void;
}

export function SelectRow<T extends string>({ label, value, options, disabled = false, onChange }: SelectRowProps<T>) {
  return (
    <label className="row">
      <span>{label}</span>
      <select
        value={value}
        disabled={disabled}
        onChange={(event) => {
          const chosen = options.find((option) => option.value === event.target.value);
          if (chosen) onChange(chosen.value);
        }}
      >
        {options.map((option) => (
          <option key={option.value} value={option.value}>
            {option.label}
          </option>
        ))}
      </select>
    </label>
  );
}

interface RadioGroupProps<T extends string> {
  title: string;
  value: T;
  options: readonly { value: T; label: string; note: string }[];
  onChange(value: T): void;
}

export function RadioGroup<T extends string>({ title, value, options, onChange }: RadioGroupProps<T>) {
  return (
    <Group title={title}>
      {options.map((option) => (
        <label className="row radio" key={option.value}>
          <input type="radio" name={title} checked={option.value === value} onChange={() => onChange(option.value)} />
          <span>{option.label}</span>
          <span className="note">{option.note}</span>
        </label>
      ))}
    </Group>
  );
}
