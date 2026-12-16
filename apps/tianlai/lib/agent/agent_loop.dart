import 'agent_provider.dart';

/// One decision and one action per round. A null action result requests another
/// decision. The caller owns all tool permissions, persistence and budgets.
abstract final class AgentLoop {
  /// One conversation reply or one approved task session, including review.
  static const maxModelCalls = 20;

  static Future<R> run<D, R extends Object>({
    required int maxRounds,
    required Future<D> Function(int round) decide,
    required Future<R?> Function(D decision, int round) act,
    required R Function() exhausted,
    required bool Function() cancelled,
  }) async {
    for (var round = 0; round < maxRounds; round++) {
      if (cancelled()) throw const AgentProviderCancelled();
      final decision = await decide(round);
      if (cancelled()) throw const AgentProviderCancelled();
      final result = await act(decision, round);
      if (cancelled()) throw const AgentProviderCancelled();
      if (result != null) return result;
    }
    return exhausted();
  }
}
