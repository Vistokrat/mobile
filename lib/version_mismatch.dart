int versionMismatches(int clientProtocol, int serverProtocol, int clientRules, int serverRules) {
  return (clientProtocol == serverProtocol ? 0 : 1) + (clientRules == serverRules ? 0 : 1);
}
