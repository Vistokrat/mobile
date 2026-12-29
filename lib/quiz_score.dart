int firstTryCount(List<int> attempts) {
  int total = 0;
  for (final int attempt in attempts) {
    total += attempt == 1 ? 1 : 0;
  }
  return total;
}
