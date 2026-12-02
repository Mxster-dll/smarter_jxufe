import 'package:smarter_jxufe/features/ims/grades/domain/recommendation_weighted.dart';

Map<String, Object?> recommendationWeightedJson(RecommendationWeighted weighted) => {
  'score': weighted.score,
  'credits': weighted.totalCredits,
  'count': weighted.totalCount,
  'core': {
    'average': weighted.coreAverage,
    'credits': weighted.coreCredits,
    'count': weighted.coreCount,
    'weight': kRecommendationCoreWeight,
  },
  'nonCore': {
    'average': weighted.nonCoreAverage,
    'credits': weighted.nonCoreCredits,
    'count': weighted.nonCoreCount,
    'weight': kRecommendationNonCoreWeight,
  },
};
