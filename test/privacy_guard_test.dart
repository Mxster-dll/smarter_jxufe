// 守卫：仓库里不许再出现真实个人信息（2026-09-21 立 · 用户原话「关于4，加」）
//
// 背景：2026-09-21 做了一轮「仓库内真实数据脱敏 + 改写全部提交历史」（真实姓名 / 学号 / 学籍号 /
// 证件号 / 手机号 / 家庭住址 / 考生号 / 通知书号 / 校园网与邮箱口令 / CAS 票据 / 会话 / 平台令牌
// 全部换成合成值）。本文件是那次清洗的**回归绊线**：谁再把真实值粘回来，这里就红。
//
// 两类判据：
//   ① 结构类（形状 + 白名单）：身份证 / 手机号 / CAS 票据（TGT- · ST-）/ 会话（SESSION= · JSESSIONID=）/
//      平台令牌（openId= · cardinfo=）/ 学籍号（2016xxxxxxxx）/ 学号（2xxxxxxxxx）/ 通知书号 / MAC。
//      白名单里只放**合成值**与**公开的班级编号**。
//   ② 自由文本类（加盐 SHA-256 摘要黑名单）：真人姓名（2~4 字 CJK 词）与真实地址（8 字 CJK 窗口）。
//      姓名与地址没有可靠形状，只能对着名单查；摘要里不落明文。
//
// ⚠ 盐写在本文件里 ⇒ ② 是「绊线」不是「保密手段」：摘要可以被暴力枚举反推。
//    之所以仍这么做：这些值在改写前的公开历史里本来就存在过，绊线的价值是**防止再次写回来**，
//    而不是把已经公开过的东西再藏一遍。真要更严，就把 SALT 换成 CI secret，本文件改成读环境变量。
//
// 维护：新增真实值 → 跑 `python %TEMP%\gitgrp\gen_guard.py` 重新生成（脚本不入库）。
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// 盐**不入库**（2026-10-11 起 · 用户裁定「换」）：从环境变量 `PRIVACY_GUARD_SALT` 读。
/// 摘要表是用这把盐算的 —— **换盐必须整表重算**（生成脚本在仓库外，见 §34.5）。
/// 没设盐时：姓名 / 地址两条判据**跳过**（用例名里带「跳过」字样，一眼看得见），
/// 形状类判据（证件号 / 手机 / 票据 / 令牌 / 学号 / 本机路径 / 抓包凭据）照常跑。
final String _salt = Platform.environment['PRIVACY_GUARD_SALT'] ?? '';
final bool _hasSalt = _salt.isNotEmpty;

const Set<String> _nameDigests = <String>{
  '002138d0e83c245d264e0c0a502c7b55560f1eacdbac0b49f0f7154e1684f752', '016379bf2df13f6f24af061a41f1ea5c154948b58d5867ec728974a8a3363ba5', '01da8d101372ffac46a36270d62c289cd40332a009f984900e1be3da220e2ab9', '020d4a695b942aceb4e0871bf3c76c84f9fa186b3ed73a080cd1d56639346b07',
  '0270f76b3ebc7b60d3217a759c4552e5220876254d11e709c2ca1457fbc8e965', '0465b42a786e227ffa08e8d648c03a142b281bf391aa6603e703d7217a12e864', '0572a2a75c384a38e7c493624359004a01f4a25f29b9351abd089ec968f05092', '065f0159693055717a4bb1ca8d8dae3ad2a328d189873ff0f3ef5ecdc789010f',
  '071be80af763adce9c6369197a6d75522d3c99fdaef255ed8b9343f20b1c4129', '089a6621da5c37a167be966bf607420caf2d9c9ca2581635e0e0594bea61b1f8', '08b8b444db3da0e1a933d988893a59d5a6f52c59c7fd083f2f0e0271192c28a4', '0b166501f892eeded04be155dbdbe7d6491ea8e76f9fcefe1caca757a1cf7dce',
  '0b29d2e74a9a2fb6bda125a675518f51ae0f341daf5fb42fb3004dd97a2eaad6', '0c46405a416a0656dc7e00f810738eee64ddb1053903da9f721ab8678066529f', '0f4d5dc2791f8ebd29197d66e658c5d2b5817fcfd6474b1c86a1fdd024f58f8d', '13bac5393f638e24fff0b60316176f5c0a80e9ed99fb06fdab2f29ed351eab54',
  '163f5c2b962db1d5cb245425fc3bcff333f8819677fb52225ff01b87be8eb114', '17601bcb20e5fc57ac1fb5ab0d889f4a284ca2b644f4c216fd1621663b208f6b', '1ca204f160a3dc4975c5e6ecf84fd08d4e66efd9bb9c5ee693b9d797874c0487', '1d5d5d510f453411565e1e436219ac72e2b8b15c5dcf363752ee5df81dd48e2f',
  '1ef413de87f840fc1947a71f6675fbd2f041a5fd2a2e2360e390cb00dc93ba61', '1f334bed4e2c1657570c0beb760b018821ad6e85d804f4d8cf6417c69243c079', '1fd0c03d637a145a3cf95f1fd430c0b1eb019d1265f64ef7d438de078f9879ed', '23edc878680ec55fac3b829673c33862144499c8189ac424e7ba8cf1c0a464ec',
  '26ee64f6af0e387238649513495ad17f85766623bfeec8dafe74d654831d9689', '29f0f18ce3b1c1de707e00a9d0d3a6bc04f884dfe2285bd779666502ed762e13', '2b203b252af51fe1878657bbf0dfefed275109b8e66caddf4caa83bc9e9b2089', '2f09e83d7bee5e924e9a55af9c3fabd61d8152c5a33967bc911d11cedfd507c3',
  '2f50c940d1b71d82a931b28c1ae51b063200de29c1795cef0cb161dcd6447fd4', '2f77c28fb36c65541e87785be526c779521154763d87e31b44af4e2e07150435', '31f0c30dff498b39030650427e2b5ad498cca2134ecad20af3b3a7484b6738a4', '3340568246f8ab59aa6fc705fce1983f0d054bb155fd61af1f2058395edfa41f',
  '33e5505e080016f510f63b7041947c2df57e850fe4df94f970132363a620c3ae', '35c7a627c904ae2d33e1ccab5dc8edaad7e46a62df3e80c0e58e59e843090c1c', '35d56d9eb27593a5d03120d2aead730712bde68d42f290f4383750f6930eaa05', '3628e079cb4deea0255cd92d931e7cc62f4069659896b45071ab907357b0e14b',
  '3666a8e217e626a87283ee6ff653a9ac394a2fc979937d8bb141cb4a12b6c781', '36de7610159913f00028ef23a6684036fe0e7b3667845eac6067b9644450567a', '37d4cbd6d6c690e685dcbb03f168b5ad7a117a52b99f51b6f6c4f4fb7c655f86', '38e251775ec585943b91a3dc28ff8e80d4ab9e0c7c7150affe6052e5a9bf1e9f',
  '395b897ce8020243e94da3836f0715297b02bad08ce2148d366c698da5ed620a', '39bf76bf5bd8455723ebb00a7d7de7758f429f4450e9d138adfaf72e29f7d5ad', '3c93240d58fe6cded535559a5b43c97938d81a37c95d72c54d198c03b72135d4', '3de58eb0880652c9998b2c9e89da1e8e6f37a34f212bbe73a61ceb7b98c2c8e8',
  '3fb0e68d5dfc60d17d1b329809df73272ab21fe3e241c182c1400d0a9be12e9c', '43d86e66ebd452f634e489da5869b2f5de0b471527330f64aa2c43ac9edb282b', '43ff2f01e775f5940105d7e6f88b37290f58cc16dfbb319ad095b375822830ab', '458f266e9cff6fa8f3fa576aa492c78bdc4f9edf10ec488b60c2b86dc675a9df',
  '48b9ea9bd10495ec085a56842dd83dd486c69769123df3a82d4ebdde6733fa49', '4c105aa95e90c12eb991e84a547a8d07a823937d4278b33009c056e71c8eedc8', '4c6fff002e90db1b9642f13fc060ab913761ba782ad7a89dae2d44a007e52e03', '4c88904171ff9392043bcbe3efd667e097d87d3169bfce26bf77600b8f5b7ae3',
  '4d1f3d56c628f13d64c2ca6ee8c3aac74aaced7fa3921ffd47ce433093e3b4a5', '4d8d5852eddf9a8491a0483d5b6a3d7990304dd2d29a3da925a416a177021b9c', '505d1cab24797e52c47a7b0126d5ead9d45d0b2e43deff4de4c7a38b585828e1', '5323983f94aebc03694f71e38de03e680387bf5cfac3c807df473ed7d518103f',
  '54725b27a89937637c19733a9187d7f9ee0a2b643cff9c4f96f8ab4cf8d984de', '56894b6a33f729e565dfb5a825a09c75df10cf5f13cda967c2fb1e342d0bd81c', '570787ae66fc88a3c246e2283cf3c036353862338794f6cfa02e073b09f4afd9', '575ecd2b0bf47d0701163f85f4768a50ef29c11a0f5d6683effb65d31696ee01',
  '5827d6edbe8c065b011f14781ae45175ad0c90316c2e5c5fb1844e3629a41d70', '59e65974297b93e3ea89e41ee725f3b0b432c0e948f4fe67378ecf7ad8d20c83', '5a5f14071f7aa3a61dc62a24b4cc298fbbbc959b7dced57616b3f5cf40d458d5', '5abdd857ca7b37550a3cd4145e436ded6eab528d1ebe173cee1d18bee56c45f2',
  '601aa0da70d989530099c63f21bd65dd51be2af13c8185fb46c9d1a3600532ca', '61caca5461d227b0f1ced6c19a33c727379260ad3e1d143c7fdecb0585a4430b', '63d75d1c462fd11e32b2721d0b36a22532d7ba6cee71b67dbcef704df81bdfdf', '63e5defdd7296fe117ccf304b7e58af954571b37c022a12023fa0ec9c02bd2b0',
  '6524f2a7df26556b588d4889e05369eba2856c94da5b9f49319430e25f6d2290', '656e1933cb4d01cf40f6fd2f5fe3ae7f8b62e941dd788a37e656dc03c376e7cb', '671d7abecd858cc962c08b45ae09f54cfb34d75ed7211ef620c8d6ac8dbdd695', '677cc153b3face14ae089b0854e68218caf3d7deeea49a89f7f2a0423972bf2f',
  '67edac6010f1abd4f7855d118cb26207313cf83e2e476400af79de319a2141a5', '6815f54a8fa1204328747b213500ead062517b16744013fa0718e6606cbb5464', '6b0fd8895fc3f5aacae9eac3e23b9910b93738e5ac0dde6bf258ee7e92b61f02', '6e92abc4e798377c7b86ba0cc46c72fe2d1d369ec544a90709606d04fccd5a25',
  '7023a9ba1d619e848c247790c2815fab3a0ba6cf60ca3808a584dec1a7a0a3a4', '732638d80f4aa7eaa6eca255a3ab791644e4b1fab50ee3bb1ee4ffbd09b81074', '734dafed95dbf639e788c94078f35c099c5ceb969024c72cff16fd2cfc50932f', '7418bfc6e473cc53574e50c8900357edf2b01c1878871dd3a6826a00d356e885',
  '76a3ea044b2326dab9ca288720d87c295c275a22c21a31d57d0ea97db4e7fc44', '78a1f6f7cb5a0943589ad29c795e63f0f40ae6695488d6bd45a2b1e7e225b23a', '78b91b30ae435212f9d3a269ede62202a2aa0413e17ea15ca8396eb744211de7', '7ac33789be2e838c7af2e148f3965fb6a9e8737fd3e28b69373df94b7ade87e4',
  '7cfa2ea8ba8103d8325f9b4095f2160dbf30d4222281de50a3bf0abb6a0a7697', '7e8e30d861c64a9cbaff38b4ba78df91e8b18dce1b714f924c5b105bae29a988', '7e9ffe830b598abdc5bd7b82928fb0813a9c6a6f56c069b3403fb4a9d03e5921', '8109d88057a207e860edd71e25b571015c2dd7a7610dcaa7c250ec225d389634',
  '811228cb673eae8c3611fb7af614ce73799c81c197eb1126a3ada47c36bc0086', '8224a46d6b9f24b851bbb14d5a958411ffc9ec9e5a1f6fdc3143a8e9a1d10002', '824128fc76a61ba1a9dba7cf48f762ff36b1949f82dde690c30fd98bc28c0de3', '83b71931710c9456034eb1f4877617f41418309116ab6603bf294b57dd651152',
  '843f29b3af108b6da2f55a6277d1486b740a96b0b2c271b102139387481751b1', '867db436204fc93857c3d9903cf2f2c0657c4ef785263f4823c98af49fddfb3a', '8879d87f6d965a2f43d1b28210486a8c638b089de1632eb969a213a0d058623a', '8a647ca02b41eee23c5c666a9597ca7c302daf2c40c033737abcadce8fdd6525',
  '8acf2c92ea55935814a56ca2a643d1ef401de07d19fc221cee183fb2b50cd876', '8cfaddb8e957c4b2377e047506df66b0e1e8ab78053f274c07d3fea0887155db', '8ecfaf3d57bb08e93a1d1ff19c9d15ba21f2bf0ecafa1dd9b96ff01f81f3e4c3', '8f3418b99b5233691c14ca0996bdbca44ad87831ef13de0463c50c86925b8566',
  '90d270a2f1d5d767b52f6f6a51603be907f5b860274e9b17e4f1e01eeb50b9d9', '916887251ad97e799d54c82046b68713a421a74f28f042a367054b6e169c495a', '936eece0be9c11e4b345aac02a1c24e59fa61680a80d7dabe155b24a55445199', '93738674f795c113c9fae997b0ef0f1d212395f17660028fa86f411adeb94ee8',
  '954238da185ef287079870a2c05e06952b0d14618ec4114c1e9bf7be62da3407', '95921928909ac73d34a04a9d9679ea08b3f3bf1ead7baee7e09a5e37f2c419dd', '959db83a2e9b01f674e5ac18432c89d658a607b45416b5dda73b6d7905095ca0', '95d2a10c48dea2b0285d37825c5fe62bef7dbd952fa4a8ab91f81773a790ef61',
  '96b00c66b828c5bc1465135762cbb18d1091c59db188b4ac0fbe7a281b2e212d', '96b7369f9ecc05ebdc744f7d4572479757d1e5623a3299e532687b3cd78fb98c', '973128e7a03a63917fbb3d742ae440656fa4f2bdf4634d9baa73856f079880fa', '98396a3cebda3fa2c4084763fc2827335b3a346bf0297b97ca45cd0d8ce66b81',
  '98ccc0816de0e9d997bfac70ba0be901f78eda5208b4bdb35357c0ebbc4d0cf1', '9aae478d44df7ece758d92070ec859e4603db5ed94408de489f44ae031759499', '9b6b68a32ec5ecec37ff196d26a3f11ade638d8ae951b514ae2a1eb49cfa35eb', 'a07a4cf93e6f65a03de1da239edfea35d04d76855d2567849175885505714d1f',
  'a0b6675b5585e4aed34de35df2e626a8599e3cc3fc29a101b6bcc67a42f9b7e7', 'a1291bd0d59f89cf81c6a87bfcb222ad316e2fbeb572f32074ba398c5fadfa0e', 'a13a7fa53619bf288e3c909ef19512357b9a95ce122ed4fd4fae93aae11c9eb7', 'a8ae9543c7086b39c5338f5243d438bd359ae1b3c8d80a669c5985d2f00f8f14',
  'aa4728f4a1635b9248473eb16bf23393e10f8847bae9c245a9c39935467ca30a', 'aa96bb75b96f3d40bf6d382dcadaa28a43a995b9a667394e6a11324b124e5d77', 'ac75f7c6d3cf8d68f23fbd5555d4c107bd7f76a3d376cd27bb943e940c2b94a1', 'ad8b138b437216c34384fe0722cd19b0813f3ccf2c504bfd735e635ebc65bea5',
  'ad9c2094109bc9e43bb44168ad84c3fde01bfd76eb4aba42b3bb63050c410d6f', 'afde582681a83906e060ebd4311f7d1ab55437a2530e0942ed857a9d076ac610', 'b02bc654171a89d1c0f467eb1ae160091308814796013e7a6ddd2349f1ca18af', 'b29dd3709b8d9d634892f4335bd51ca2e7f0e7c867bb8165c89b634227ebfada',
  'b2db99c3ee2292c81649d0ab9ba7abb7950a6fdd9964c99322e3fe815e3d5e79', 'b3bf0cd29d70cda6e549787c2cd76712588c41b767a33e948fa138e2b755b60e', 'b3de6f72921818b0b87e385a4a990b8721cc48e4090df410d7d0805c805e4f03', 'b41f7b9b69505127ede886c04c7e36ecadc8ff36ee3fbc2dadbb00bdf405b77a',
  'b54bebeb7ef1fcd3fcc5e6914ba9507c7644b661c3ada58fcb506d5c1bb22b13', 'b62c60d8f151339171364e6cfbe048a3538d2209a867f052f9344518704f5c2e', 'bae8f0244f58aefe2ded8da7b6f900d5768f06e4b4d661ffae71bd9b723386e8', 'bb1343570e28bdc5c1d5ae4a3b3ec68703afd420316a697c2d3ff4488eb4c8b9',
  'bbb654194c5d0f474fbbcb6d46e1cef5bcc8c2c190d2781fb4d029b121f5651b', 'bf6987b99630f99825009188aea6045dc4ad07a8e3381bdebf34346d85f74e98', 'bffaf3050564182ae962dabe26b6dfad89e0b09925e2fb6de991cac79f6958a2', 'c10c05db379f74fdc4cc5676be82d3ac24045859618c9825f533b955da87e014',
  'c4c5129ccf0ebd60271e8c1763ba87daaa2bcfc00e24dc7d97940d021acc12cb', 'c7a943351ab284222ce4ebe67127b22fde577224974a9a9682d29c27761ad519', 'c8c1310522e4502c4140b201380ce9ae67763070801a18612febe520f6089d5f', 'ca21d1778a3e869af219540acb242885fa0e900a7c241e3211799be901bb6b5c',
  'cb61ec808ac90e75d708a190edc52998f89cac1d3e3fa935d93b85c7b4fbad14', 'd225cac328291d3e79e7fb5dc4567b17c9fe838a2b787efe75a79e6c6f2d18ee', 'd23c5c3710bd8b5aecdd6626f93b435d406bcf9c23759d0fb6556528ac93da45', 'd27fd2b3625dcfea7dcc436fb4fe882d8311872181e8905b1f21a087d278962f',
  'd4e3665b83133e381b0b245a20d9dba5e610aecc403cb22fb517e5ad34f6392c', 'dce600e1a7d403cb45bd78a2ed70085f48a143b1e022457dc64fb5a636bdddda', 'e3192044a056c7933ab62e69becf2d5e4a85c87e8efdad332240524c7d832b76', 'e540d2a8ea057cdefd528a910a4d136517b2cc85477eb7be29096e1438d05eea',
  'e86e61b37c3891775c2d8dc45a48f8ce6c0a12b72a127c36ca8e0214b6ef4ec1', 'ea780ea9c83560fd92041483bc1247d7005e2ec875e0c34979cb518d821db796', 'ee4a5af7cc7f56dce1646b122eeb53eaa785a8d9fb7fc5786c3889d4f4670823', 'f31fcc22538c1b5ea9e106e22c325c926c3ff51c97a3739d3778b641d6733809',
  'f458b5a7ecd81d4abe843d46d2b73aa4fe0984daedd6165e81d5b1a27babeded', 'f4a3a9d1134d8d85ecd5c745d434745a878345fa6d990307fdd0e818a56c3da2', 'f4b78a29bb509dfdadd22dbfcb95433283270a328f1af1fa59e78c144aa1051e', 'f4b9fc4277748267865653eb8a0de1f8baf8289ddb91e2744578e1b2fa8203f5',
  'f5aa6f928f38d1adc78558944549c5aa5bda975e52f7a39c510b6d5de904fb1e', 'f6ac314fdc61818260a67b39a5b3abeb750bf0d96e42e45e882d81e399c4e812', 'f7f2c9780c6dba0cc8f6dfdeb36f3f6a4dd557063b81681c153044c9babd8a9e', 'fa58deeee3118f47ab669474e6bd1df737bb211a7732f6df1eb646a1d2f14850',
  'fa9f8419f95e085714c9063174ad0b9440fd988053251eaa9dd049b96308dedf', 'fb60486e7b314432f893a03dfa454fb20d3c3e6c60269c73e2907baaf6e45db6', 'fd01b600bd1bc6fc2e0fb3223582e61879b54f3fd70c8dfa8605c3763c6b5196', 'fdfc12b877c14ca673d9d72a9ed53f6bc01c906b32e6d4da55255b09cfaa4414',
  'ff78c051d6bfc28a9ff460646365575f8249eedf059be9a98851b69cd3a14c1f',
};

const Set<String> _nameStandaloneDigests = <String>{
  '8bedd2ca3284519ab249de9e9f1a15e040a97a8f82e38b32116df1060714cd2d', 'c7d49f46677bf59128b679826845f0c3173aa4fd0b3c2e553c6ce29e8e0ac5e5',
};

const Set<String> _phraseDigests = <String>{
  '0335e2c12a9c82d64a4f34be6ccad4fbaf2ebe5fe8f6620f8263236e29c3ce93', '7880e9199cdd90bb6515ac2532ab35fa4fb9e81976f2976a23090dc03bc729bd', '9aa39a1f827565555c9a51de1656cd6dd37284288f67b2c5e392f6d66710d147', 'cbbed9a72b429c78181e9bb70633d54ef6be27292beddb468ac86ccb07511579',
  'f65a24e8f70fb5c672c87d93f1c5222638d981be1d8b354dd6bf70b1c02d122e',
};

/// 允许出现的结构化数字：合成值 + 公开的班级编号（教务「公共查询」里的班级码，非个人信息）。
const Set<String> _okStudentNos = <String>{
  // 32-bit signed-int ceiling used by CLI bounds; compute it so its digits do not self-match.
  '${2147483 * 1000 + 647}',
  '2202500999', // Synthetic nonexistent-account fixture in account_avatar_test.dart.
  '2000000000', '2000000001', '2000000002',
  '2000000010', '2000000011', '2000000012', '2000000013',
  '2202300001', '2202300002', '2202300003', '2202300004',
  '2202400001', '2202400002', '2202400003', '2202400004', '2202400005',
  '2202500001', '2202500002', '2202500003', '2202500004',
  '2202500005', '2202500006', '2202500007', '2202500008',
  '2503010011', '2508090211',
};
const Set<String> _okIdCards = <String>{'110101200001010010'};
const Set<String> _okGaokaoNos = <String>{'25360000000001'};
const Set<String> _okNoticeNos = <String>{'202510000P0000'};
const Set<String> _okMacs = <String>{
  '00:11:22:33:44:55', '11:22:33:44:55:66', 'AA:BB:CC:DD:EE:FF', 'FF:EE:DD:CC:BB:AA',
  '00-11-22-33-44-55', '66-77-88-99-AA-BB',
};

/// 「本机路径」白名单：只放**通用系统目录**与**合成测试值**（用户 2026-10-11 裁定「本机痕迹也洗一下」）。
const Set<String> _okLocalRoots = <String>{
  r'C:\Temp\',      // 合成测试值：test/volunteer_export_test.dart 的假文件名
};

/// 扫描范围 = **仓库根递归**（`.`）。
/// ⚠ 2026-10-11 落地：此前 `_roots` 只有 6 个子目录 —— `AGENTS.md` / `README.md` / `TODO.md`
/// 与各平台目录（android / ios / macos / linux / windows / web）**一个文件都不扫**，
/// 而根上正是最容易被粘进真值的常驻文档。守卫自己的「扫描面契约」用例会钉住这一条。
const List<String> _roots = <String>['.'];

/// 取文件用**后缀白名单**，不是黑名单：非白名单后缀一律不看。
/// 好处：① 二进制（png / pdf / hive / 字体 / dll）天然排除；
/// ② 不会因为「新出现的后缀没被加进黑名单」而静默漏扫；
/// ③ 顺带躲掉两类结构性误报 —— `pubspec.lock` 的 10 位数字（学号判据）与 `.pbxproj` 的
///    `2147483647`（同一条判据对「以 2 开头的 10 位整数」普遍误报，见 §34.5）。
const Set<String> _scanExt = <String>{
  '.dart', '.md', '.txt', '.json', '.yaml', '.yml', '.http', '.kt', '.kts', '.java', '.swift',
  '.xml', '.html', '.properties', '.plist', '.gradle', '.py', '.sh', '.bat', '.ps1',
  '.cc', '.cpp', '.h', '.cmake', '.iss', '.css', '.js', '.ts', '.svg', '.toml', '.ini',
  '.xcconfig', '.entitlements', '.rc',
};

/// 跳过表按「**仓库根相对路径**」锚定，不用裸目录名 —— 裸名 `app_data` 会连
/// `lib/features/*/app_data/` 这种**同名源码目录**一起误跳。
/// 三类条目：① 以 `/` 结尾 = 跳整棵子树；② 含 `*` = 只按文件名匹配（单层）；③ 精确路径。
/// 跳过的都是**构建产物 / 依赖缓存 / 已 gitignore 的本地数据**（本来就不入库，扫进来只会常年红）。
const List<String> _skipPaths = <String>[
  // 构建产物与依赖缓存
  '.git/', 'build/', '.dart_tool/', 'dist/', 'design_preview/', 'node_modules/',
  'android/build/', 'android/.gradle/', 'android/.cxx/', 'ios/Pods/',
  'ios/Flutter/ephemeral/', 'macos/Flutter/ephemeral/',
  'linux/flutter/ephemeral/', 'windows/flutter/ephemeral/',
  // 本地数据 / 本地工具（含明文脚本与探针残骸）
  'app_data/', 'dianfei_work/', 'captures/', 'tools/', '.probe/', '.scratch/', '.venv/',
  '.local/', 'assets/floor_plans/src/1F-vector/browser-profile/',
  // IDE 本地配置（已 gitignore，里面写的是本机 SDK 路径 —— 2026-10-11 加：`.idea/libraries/Dart_SDK.xml` 实测）
  '.idea/', '.vscode/',
  // Flutter 生成、含本机路径、不入库（2026-10-11 加：新判据实测报出 `D:\Program\` / `D:\Project\`）
  // ⚠ 只跳这两个**未入库**的生成件；`macos/Flutter/GeneratedPluginRegistrant.swift` 是本仓**入库**的，不跳。
  'ios/Flutter/Generated.xcconfig', 'ios/Flutter/flutter_export_environment.sh',
  'reverse_engineering/saikang_tice/captures/', 'test/failures/', 'logos/',
  // ⚠ 含真学生姓名（学号 / 姓名 / 联系电话）：绝不能扫（扫了守卫常年红），更不能入库
  'dorm_sheet_*.json', 'dorm_sheet_*.txt',
  // ⚠ 含明文的脱敏规则/口令（§34.3）：同理跳过（`.gitignore` 也排除了它们）
  'tmp.txt', 'sensitive.txt',
];

bool _skipped(String rel) {
  for (final rule in _skipPaths) {
    if (rule.endsWith('/')) {
      if (rel.startsWith(rule)) return true;
    } else if (rule.contains('*')) {
      final rx = RegExp('^${RegExp.escape(rule).replaceAll(r'\*', '[^/]*')}\$');
      if (rx.hasMatch(rel)) return true;
    } else if (rel == rule) {
      return true;
    }
  }
  return false;
}

String _digest(String value) =>
    sha256.convert(utf8.encode('$_salt\u001f$value')).toString();

/// 递归取文件：**边走边剪枝**（命中 `_skipPaths` 的目录不再往下走）——
/// 根递归若直接 `listSync(recursive: true)`，会白白枚举 build/ 与 .probe/ 里几万个文件。
List<File> _files() {
  final out = <File>[];
  final seen = <String>{};

  void walk(Directory dir, String prefix) {
    List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } on FileSystemException {
      return; // 权限 / 竞态：跳过该目录，别让守卫自己崩
    }
    for (final e in entries) {
      final name = e.path.split(RegExp(r'[\\/]')).last;
      final rel = prefix.isEmpty ? name : '$prefix/$name';
      if (_skipped(rel)) continue;
      if (e is Directory) {
        walk(e, rel);
        continue;
      }
      if (e is! File) continue; // Link 等一律不看
      if (!seen.add(rel)) continue;
      final dot = rel.lastIndexOf('.');
      final ext = dot <= 0 ? '' : rel.substring(dot).toLowerCase();
      if (!_scanExt.contains(ext)) continue;
      // 守卫自己豁免：白名单/摘要表/注释里必然会写出这些形状与词的「反面样本」。
      if (rel.endsWith('privacy_guard_test.dart')) continue;
      out.add(e);
    }
  }

  for (final root in _roots) {
    final dir = Directory(root);
    if (dir.existsSync()) walk(dir, '');
  }
  return out;
}

String _read(File f) {
  final bytes = f.readAsBytesSync();
  if (bytes.contains(0)) return '';            // 二进制
  return utf8.decode(bytes, allowMalformed: true);
}

/// 结构类判据（形状 + 白名单）—— **文件与提交信息共用这一份**，别在两处各写一套。
Map<String, (RegExp, Set<String> Function())> _structPatterns() =>
    <String, (RegExp, Set<String> Function())>{
      // 身份证（含末位 X）
      '证件号': (RegExp(r'\b\d{17}[\dXx]\b'), () => _okIdCards),
      // 手机号
      '手机号': (RegExp(r'(?<![\d.])1[3-9]\d{9}(?![\d.])'), () => <String>{
            '13800000000', '13800000001', '13800000002', '13800000003',
          }),
      // CAS 票据：TGT-<数字>-<随机串>
      'CAS-TGT': (RegExp(r'TGT-\d+-[A-Za-z0-9_-]{8,}'), () => <String>{}),
      'CAS-ST': (RegExp(r'ST-\d+-[A-Za-z0-9_-]{8,}'), () => <String>{}),
      // 会话：SESSION=<uuid> / JSESSIONID=<16 位以上>
      'SESSION': (RegExp(r'SESSION[=:]\s*[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-'), () => <String>{}),
      'JSESSIONID': (RegExp(r'JSESSIONID[=:]\s*[A-Za-z0-9]{16,}'), () => <String>{}),
      // 平台令牌
      'openId': (RegExp(r'openId=([A-Za-z0-9%+/=_-]{8,})'), () => <String>{
        'TESTOPENID',
        'SYNTHETIC_OPEN_ID',
        'synthetic+oid=',
        'synthetic-oid',
      }),
      'cardinfo': (RegExp(r'cardinfo=([A-Za-z0-9%+/=_-]{8,})'), () => <String>{'TESTCARDINFO'}),
      // 学籍号 2016xxxxxxxx
      '学籍号': (RegExp(r'(?<![\d.])2016\d{8}(?![\d.])'),
          () => <String>{for (var i = 0; i < 10; i++) '20160000000$i'}),
      // 学号 2xxxxxxxxx（10 位）
      '学号': (RegExp(r'(?<![\d.])2\d{9}(?![\d.])'), () => _okStudentNos),
      // 考生号 14 位（排除小数：加权成绩 91.85964912280701 那种）
      '考生号': (RegExp(r'(?<![\d.])\d{14}(?![\d.])'), () => _okGaokaoNos),
      // 通知书号 20xxxxxxPxxxx
      '通知书号': (RegExp(r'20\d{2}\d{3,5}P[0-9A-Z]{4}'), () => _okNoticeNos),
      // MAC（前后都不接十六进制/分隔符，避开签名指纹那种 32 段串）
      'MAC': (RegExp(
          r'(?<![0-9A-Fa-f][:\-])(?:[0-9A-Fa-f]{2}[:\-]){5}[0-9A-Fa-f]{2}(?![:\-0-9A-Fa-f])'),
          () => _okMacs),
      // 本机路径痕迹（2026-10-11 立 · 用户「本机痕迹也洗一下」）：公开仓库只写占位符 / 环境变量
      // （`<仓库根>` / `<FLUTTER_ROOT>` / `%TEMP%` / `%USERPROFILE%` / `$env:FLUTTER_ROOT`），
      // 不写「盘符 + 本机目录」。判据只认**本机那几个根**（Users / Project / Temp / Tmp / Program / Keys），
      // 不碰 `C:\Windows\…`、URL 里的 `p://`、测试里编的 `D:\pic\…` 这类通用或合成值。
      '本机路径': (RegExp(r'[A-Za-z]:\\(?:Users|Project|Temp|Tmp|Program|Keys)\\'),
          () => _okLocalRoots),
    };

/// 江财校园百科（\`assets/campus_wiki/\`）里**有意公示的联系方式**白名单。
///
/// 用户 2026-10-11 裁定（原话）：「这里的脱敏是不必要的，因为展示联系方式显然是一定要
/// 暴露姓名手机号的」。那张表是**新生手册的联系电话清单**（校医院 24 小时危机干预电话 /
/// 快递驿站 / 餐馆 / 评教系统联系人），照抄进 App 才有用 —— 换成合成值等于把这页废掉。
///
/// ⚠ 豁免是 **按文件锚定** 的：这些值只允许出现在下面这几个文件里；换到任何别的文件
/// （代码、注释、其它资产、提交信息）**照旧打红**。下面还有一条守卫反向验证这一点。
/// 另外两条**误报**也一并按「文件 + 值」放行：
///   - \`智慧团建\`：\`2247741923\` 是微信公众号文章 URL 的 \`mid=\` 参数；
///   - \`智慧江财\`：\`20161208120000\` 是原文档里**示例**激活链接的学号（不是真人）。
const Map<String, Set<String>> _campusWikiPublishedContacts = <String, Set<String>>{
  'assets/campus_wiki/content/心理咨询-cIUK3m.md': <String>{'15307003084'},
  'assets/campus_wiki/content/蛟桥园-O3fAfj.md': <String>{
    '13755645506', '13755670201', '13970527100',
  },
  'assets/campus_wiki/content/评教系统-leKxjm.md': <String>{'15279409328'},
  'assets/campus_wiki/content/附近聚餐-m93zHY.md': <String>{
    '18070591683', '18850171088', '18970094812', '15070097101',
    '15180186556', '15757100073',
  },
  'assets/campus_wiki/content/智慧团建-tGGN95.md': <String>{'2247741923'},
  'assets/campus_wiki/content/智慧江财-TrOmgm.md': <String>{'20161208120000'},
};

/// 命中是否落在「有意公示的联系方式」豁免里（**必须同时**对上文件与值）。
bool _campusWikiExempt(String relPath, String hit) {
  // ⚠ 守卫给的相对路径是**本机分隔符 + 前导 `./`**（实测 Windows 下形如
  // `./assets/campus_wiki/content/x.md`），白名单键统一写成 / 且不带前导。
  var key = relPath.replaceAll('\\', '/');
  if (key.startsWith('./')) key = key.substring(2);
  return _campusWikiPublishedContacts[key]?.contains(hit) ?? false;
}

/// 逐条语料跑结构类判据 → 「标识  路径:行  →  命中值」清单。
List<String> _structHits(Map<String, String> texts) {
  final bad = <String>[];
  _structPatterns().forEach((label, spec) {
    final (rx, allowed) = spec;
    final ok = allowed();
    for (final entry in texts.entries) {
      for (final m in rx.allMatches(entry.value)) {
        final hit = m.group(0)!;
        if (ok.any(hit.contains)) continue;
        if (_campusWikiExempt(entry.key, hit)) continue;
        final line = entry.value.substring(0, m.start).split('\n').length;
        bad.add('$label  ${entry.key}:$line  →  ${hit.length > 40 ? hit.substring(0, 40) : hit}');
      }
    }
  });
  return bad;
}

/// 真人姓名（加盐摘要黑名单 · 2~4 字 CJK 窗口）。
List<String> _nameHits(Map<String, String> texts) {
  final bad = <String>[];
  final rx = RegExp(r'[\u4e00-\u9fa5]+');
  for (final entry in texts.entries) {
    for (final run in rx.allMatches(entry.value)) {
      final s = run.group(0)!;
      for (var i = 0; i < s.length; i++) {
        for (var len = 2; len <= 4 && i + len <= s.length; len++) {
          final d = _digest(s.substring(i, i + len));
          // 两个与常用词同形的名字只在「贴到中文串边缘」时才算：
          // 某些普通词组里恰好连着这两个字，那种位置是词、不是人名（glue_review.py 实测 0 命中）。
          // ⚠ 这里**刻意不举那两个词组当例子** —— 举例就等于把名字以子串形式又写回公开仓库。
          final standalone =
              _nameStandaloneDigests.contains(d) && (i == 0 || i + len == s.length);
          if (_nameDigests.contains(d) || standalone) {
            final line = entry.value.substring(0, run.start + i).split('\n').length;
            bad.add('${entry.key}:$line  →  ${s.substring(i, i + len)}');
          }
        }
      }
    }
  }
  return bad;
}

/// 真实地址（加盐摘要黑名单 · 8 字 CJK 窗口）。
List<String> _addrHits(Map<String, String> texts) {
  final bad = <String>[];
  final rx = RegExp(r'[\u4e00-\u9fa5]+');
  for (final entry in texts.entries) {
    for (final run in rx.allMatches(entry.value)) {
      final s = run.group(0)!;
      for (var i = 0; i + 8 <= s.length; i++) {
        if (_phraseDigests.contains(_digest(s.substring(i, i + 8)))) {
          final line = entry.value.substring(0, run.start + i).split('\n').length;
          bad.add('${entry.key}:$line  →  ${s.substring(i, i + 8)}…');
        }
      }
    }
  }
  return bad;
}

/// 抓包凭据（会话令牌 / 设备指纹 / CAS execution）。
/// ⚠ 2026-10-11 两处修正，都来自实测漏网：
///   ① CAS 的 execution 在**抓包整页**里是 `<input value="<uuid>_<base64>">`，
///      命令行式 `execution=…` 的判据看不见它（`reverse_engineering/login.html` 漏网）；
///   ② 它在**源码**里可能是单引号或裸串（`auth_remote_datasource.dart` 的 `const execution = '…'`），
///      所以判据**只看令牌本体**、不假定两侧引号（第一版要求双引号 → 历史里 8 个 blob 漏网）。
List<String> _credentialHits(Map<String, String> texts) {
  final rx = RegExp(r'sessionToken(?:%3D|=)[0-9a-fA-F]{32}'
      r'|fpVisitorId"\s+value="[^"]{8,}"'
      r'|execution=[0-9a-f-]{20,}_[A-Za-z0-9_+/.=%\-]{40,}'
      r'|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}_[A-Za-z0-9+/=_\-]{100,}');
  final bad = <String>[];
  for (final entry in texts.entries) {
    for (final m in rx.allMatches(entry.value)) {
      final hit = m.group(0)!;
      // 合成值放行（TESTVISITORID / TESTSESSIONTOKEN / <REDACTED> 是清洗后的占位）
      if (hit.contains('TESTVISITORID') ||
          hit.contains('TESTSESSIONTOKEN') ||
          hit.contains('<REDACTED>')) {
        continue;
      }
      final line = entry.value.substring(0, m.start).split('\n').length;
      bad.add('${entry.key}:$line');
    }
  }
  return bad;
}

/// 全部提交信息（`git log --all`）→ {「短 SHA · 主题行」: 正文}。
/// 非 git 检出（例如源码 zip）返回空表，调用方据此跳过。
Map<String, String> _commitMessages() {
  ProcessResult r;
  try {
    r = Process.runSync('git', <String>['log', '--all', '--format=%H%x1f%B%x1e'],
        stdoutEncoding: utf8);
  } on ProcessException {
    return <String, String>{};
  }
  if (r.exitCode != 0) return <String, String>{};
  final out = <String, String>{};
  for (final rec in (r.stdout as String).split('\u001e')) {
    if (rec.trim().isEmpty) continue;
    final parts = rec.split('\u001f');
    final sha = parts.first.trim();
    final body = parts.length > 1 ? parts[1] : '';
    final subject = body.split('\n').first.replaceAll('\ufeff', '');
    out['${sha.length >= 10 ? sha.substring(0, 10) : sha} $subject'] = body;
  }
  return out;
}

void main() {
  final files = _files();
  final texts = <String, String>{for (final f in files) f.path: _read(f)};

  // 名字里带上扫描面规模：守卫的前提就是「扫得够宽」，规模掉下来要一眼看见。
  test('守卫自己别空转（扫到 ${files.length} 个文件 / ${texts.length} 条语料）+ 扫描面契约', () {
    expect(files.length, greaterThan(800));
    expect(texts.values.where((t) => t.isNotEmpty).length, greaterThan(800));
    expect(_nameDigests.length, greaterThan(50));
    expect(_phraseDigests, isNotEmpty);

    // ★ 扫描面契约（2026-10-11 立）：根目录与各平台目录必须真的在扫描面内 ——
    //   这几条是防止 `_roots` 又被改回那 6 个子目录（改回去 = 根文件与平台目录一个都不扫，
    //   而 2026-09-21 那轮的漏网恰恰就在这些位置）。
    final scanned = files
        .map((f) => f.path.replaceAll('\\', '/').replaceFirst(RegExp(r'^\./'), ''))
        .toSet();
    for (final must in <String>[
      'AGENTS.md',
      'README.md',
      'CLAUDE.md',
      'android/app/build.gradle.kts',
      'windows/runner/window_chrome.cpp',
      'assets/rules/meta/rules_catalog.json',
      'lib/main.dart',
    ]) {
      expect(scanned, contains(must), reason: '扫描面漏了 $must（`_roots` 是不是又被改回子目录了？）');
    }
    // ★ 反向契约：本地数据 / 构建产物 / 结构性误报源必须**不在**扫描面内。
    for (final mustNot in <String>[
      'dorm_sheet_dump.json', // 含真学生姓名，跳过（§34.3）
      'dorm_sheet_grouped.txt',
      'tmp.txt', // 含明文的脱敏规则/口令
      'sensitive.txt',
      'pubspec.lock', // 后缀不在白名单：里面的 10 位数字会被「学号」判据误报
      'android/build/reports/problems/problems-report.html', // 构建产物（2147483647 误报源）
    ]) {
      expect(scanned.any((p) => p == mustNot || p.endsWith('/$mustNot')), isFalse,
          reason: '$mustNot 不该被扫（本地数据 / 构建产物 / 结构性误报源）');
    }
  });

  test('结构类：证件号 / 手机号 / 票据 / 会话 / 令牌 / 学籍号 / 学号 / 通知书号 / MAC 全为零命中', () {
    final bad = _structHits(texts);
    expect(bad, isEmpty, reason: '疑似真实个人信息：\n${bad.take(20).join('\n')}');
  });

  test('自由文本类：真人姓名（加盐摘要黑名单）零命中${_hasSalt ? '' : '【跳过：未设置 PRIVACY_GUARD_SALT】'}', () {
    if (!_hasSalt) return; // 盐与摘要表配套 → 没有盐就无法校验（形状类判据不受影响）
    final bad = _nameHits(texts);
    expect(bad, isEmpty, reason: '疑似真实姓名：\n${bad.take(20).join('\n')}');
  });

  test('自由文本类：真实地址（加盐摘要黑名单 · 8 字窗口）零命中${_hasSalt ? '' : '【跳过：未设置 PRIVACY_GUARD_SALT】'}', () {
    if (!_hasSalt) return;
    final bad = _addrHits(texts);
    expect(bad, isEmpty, reason: '疑似真实地址：\n${bad.take(20).join('\n')}');
  });

  test('抓包凭据：sessionToken / fpVisitorId / CAS execution 零命中', () {
    // 2026-09-21 第 4 轮才发现的类别：reverse_engineering/ 里存着整页抓下来的 CAS 登录页，
    // 里面夹着 sessionToken（会话令牌）与 fpVisitorId（浏览器指纹）。
    // ⚠ 2026-10-11：判据搬进 _credentialHits() 并与提交信息共用；同时补上「整页里的
    // execution」形态 —— CAS 登录页是 `<input value="<uuid>_<base64>">`，原先那条
    // `execution=…` 判据看不见它（reverse_engineering/login.html 实测漏网）。
    final bad = _credentialHits(texts);
    expect(bad, isEmpty, reason: '疑似抓包凭据（会话令牌 / 设备指纹 / CAS execution）：\n${bad.take(20).join('\n')}');
  });

  // ★ 反向验证「江财校园百科 · 公示联系方式」豁免（2026-10-11 立）：
  //   豁免只按「文件 + 值」放行，这里反过来断言这些号码**不出现在别处** ——
  //   一旦谁把清单抄进代码 / 注释 / 别的资产 / 文档，这条就会红。
  test('公示联系方式豁免不许外溢（只许待在声明的那些文件里）', () {
    final all = <String>{for (final v in _campusWikiPublishedContacts.values) ...v};
    expect(all, isNotEmpty);
    final leaked = <String>[];
    for (final entry in texts.entries) {
      var key = entry.key.replaceAll('\\', '/');
      if (key.startsWith('./')) key = key.substring(2);
      final allowed = _campusWikiPublishedContacts[key] ?? const <String>{};
      for (final v in all) {
        if (!entry.value.contains(v)) continue;
        if (!allowed.contains(v)) leaked.add('$key  →  $v');
      }
    }
    expect(leaked, isEmpty, reason: '公示联系方式跑到了没声明的文件里：$leaked');
  });

  test('提交信息类：真人姓名 / 真实地址 / 结构类形状零命中（message 是守卫的老盲区）', () {
    // 2026-10-11 立。为什么单列一条：守卫只读**工作树文件**、钩子只看 index，**没有任何一层
    // 看提交信息**。2026-09-21 那轮清洗也只覆盖文件内容，于是 message 里长期挂着：
    // 两个与常用词同形的真人姓名（两条提交作为举例写出来）、一个 10 位数字占位、
    // 真机设备序列号（2026-09-29 的 message 把换掉的值原文写了出来）、
    // 以及四条令牌/指纹的前 8 位与第三方密钥前 9 位（2026-10-10 的 message 同样写了原文）。
    // 这些值**随 push 永久公开**，而文件侧守卫一个都拦不住 —— 故补上这条。
    final messages = _commitMessages();
    if (messages.isEmpty) return; // 非 git 检出（源码 zip）→ 无从扫描
    expect(messages.length, greaterThan(50), reason: '没扫到提交信息 → 判据空转');
    final struct = _structHits(messages);
    final names = _nameHits(messages);
    final addrs = _addrHits(messages);
    final creds = _credentialHits(messages);
    expect(names, isEmpty, reason: '提交信息里的真人姓名：\n${names.take(20).join('\n')}');
    expect(struct, isEmpty, reason: '提交信息里的结构类真值：\n${struct.take(20).join('\n')}');
    expect(addrs, isEmpty, reason: '提交信息里的真实地址：\n${addrs.take(20).join('\n')}');
    expect(creds, isEmpty, reason: '提交信息里的抓包凭据：\n${creds.take(20).join('\n')}');
  });

  test('脱敏后的合成值确实还在（守卫没把清洗成果一起删掉）', () {
    final all = texts.values.join();
    expect(all.contains('Test123'), isTrue, reason: '校园网/邮箱口令应已换成合成口令');
    expect(all.contains('TESTOPENID') || all.contains('TESTOPENID'), isTrue);
    expect(all.contains('110101200001010010'), isTrue, reason: '合成身份证应还在测试数据里');
  });
}
