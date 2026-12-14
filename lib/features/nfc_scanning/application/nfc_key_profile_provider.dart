import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/nfc/mifare_key_profile.dart';

final mifareKeyProfileStoreProvider = Provider<MifareKeyProfileStore>(
  (ref) => MifareKeyProfileStore(),
);

final mifareKeyProfilesProvider = FutureProvider<List<MifareKeyProfile>>(
  (ref) => ref.watch(mifareKeyProfileStoreProvider).list(),
);
