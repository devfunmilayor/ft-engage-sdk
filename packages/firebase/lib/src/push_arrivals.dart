abstract interface class PushArrivals {
  Future<void> keep(String send);

  Future<List<String>> take();
}
