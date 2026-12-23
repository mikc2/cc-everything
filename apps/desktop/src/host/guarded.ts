/**
 * Wraps an event listener so that what it throws is reported, instead of being
 * lost inside the event system that called it.
 */
export function guarded<T>(
  what: string,
  listener: (event: T) => void,
  report: (what: string, error: unknown) => void,
): (event: T) => void {
  return (event) => {
    try {
      listener(event);
    } catch (error) {
      report(what, error);
    }
  };
}
