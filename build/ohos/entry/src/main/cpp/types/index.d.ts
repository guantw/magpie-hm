export const start: (home: string, temp: string, onChange: (message: string) => void) => number;
export const send: (socket: number, message: string) => void;
export const stop: (socket: number) => void;
