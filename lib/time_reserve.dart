int remainingReserve(int reserve, int spent) => spent <= 20000 ? reserve : spent >= reserve + 20000 ? 0 : reserve + 20000 - spent;
