#!/usr/bin/env bash
# Vuelve a meter 21 fallos ya arreglados en una copia de studioai y corre los tests que deberían verlos.
# Cada test de la lista tiene que FALLAR. No toca el repositorio abierto: usa un worktree propio y lo borra.
# Uso: bash comprobar.sh <carpeta de studioai> [commit]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$1"
commit="${2:-origin/claude/project-thread-4vcz26}"
work="$(mktemp -d)"
trap 'git -C "$repo" worktree remove --force "$work/app" 2>/dev/null || true; rm -rf "$work"' EXIT
git -C "$repo" fetch -q origin claude/project-thread-4vcz26
git -C "$repo" worktree add -q --detach "$work/app" "$commit"
# Configuración local que no está en git.
for f in StudioAI/GoogleService-Info.plist StudioAI/StudioAI/GoogleService-Info.plist; do
  if [ -f "$repo/$f" ]; then cp "$repo/$f" "$work/app/$f"; fi
done
git -C "$work/app" apply "$here/fallos.patch"

tests=(
  HomePreloadServiceTests/test_refreshPicksUpUniverseCreatedAfterTheFirstSnapshot
  HomePreloadServiceTests/test_aFailedPreloadCanBeRetriedInsteadOfSpinningForever
  MonetizationPolicyTests/test_cefrRetakeLockedPresentsForFreeAndNotForPro
  CefrMetricsUnitProgressTests/test_cardsOnlySeenDoNotCountAsCompleted
  OnboardingJourneyStateTests/test_secondExperienceIsNeverOfferedAgainAfterNotNow
  FlashcardRoundTests/test_aShortLastRoundStaysShort
  LearningSummaryTests/test_aBuildOverlappingAPracticeIsNotCachedAsFresh
  LearningSummaryTests/test_aLateBuildCannotMoveTheSummaryBackToThePreviousUnit
  PracticeLedgerServiceTests/test_pendingRecognitionsFromSeveralSessionsAreCollapsedTogether
  PracticeLedgerServiceTests/test_aSessionWithoutALanguageCountsForNothing
  StreakBaselineTests/test_onceEveryLanguageIsMigratedTheCacheIsNotReadAgain
  PracticeProgressServiceTests/test_aFullFirstPageStillReadsTheRestOfTheStreak
  PracticeProgressServiceTests/test_badgesEarnedOnAnotherDeviceAreLoadedOnceOnThisOne
  CardDeckPhysicsTests/test_aFlickAfterAPauseThrows
  ModelDecodingTests/test_cefrQuizQuestionShuffledOptionsKeepsEveryFieldButOptionOrder
  RoleplayViewModelTurnTests/test_theLearnersLineReachesTheModelOnceAsThePromptAndNotAlsoInTheHistory
  RoleplayViewModelTurnTests/test_noEvaluatorRunsForATurnWhoseReplyWasCancelled
  CEFRQuizPlayerViewModelTests/test_eachActivityLogsItsAnswersUnderItsOwnType
  RecommendationEngineTests/test_cancelledEvaluationStopsBeforeTheNextRule
  NotificationOrchestratorTests/test_reconcilingAnUnchangedScheduleWritesNothing
  NotebookExercisesLimitTests/test_theMonthlyLimitPerNotebookOpensThePrePaywallInsteadOfAnError
  RoundProgressTransferServiceTests/test_everyAttemptOfARoundSendsTheSameOperationId
  OnboardingV3CoordinatorTests/test_theSummaryShowsBeforeTheJourneySaveAnswers
  AppErrorLocalizerTests/test_googleCanceled_showsNothing
)
only=()
for t in "${tests[@]}"; do only+=("-only-testing:StudioAITests/$t"); done
simulator="$(xcrun simctl list devices available | grep -F "    StudioAI CI (" | head -1 | grep -oE '[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}')"
log="${TMPDIR:-/tmp}/fallos-pasados.log"
xcodebuild test -project "$work/app/StudioAI/StudioAI.xcodeproj" -scheme StudioAI \
  -destination "platform=iOS Simulator,id=$simulator" -derivedDataPath "$work/derived" \
  -parallel-testing-enabled NO -test-timeouts-enabled YES -maximum-test-execution-time-allowance 60 \
  "${only[@]}" > "$log" 2>&1 || true

echo "Registro: $log"
if ! grep -qE "^Test [Cc]ase .*(passed|failed)" "$log"; then
  echo "No corrió ningún test. Errores:"
  grep -E "error:" "$log" | sort -u | head -20
  exit 1
fi
for t in "${tests[@]}"; do
  lines="$(grep -E "^Test [Cc]ase .*${t##*/}[^A-Za-z0-9_]" "$log" || true)"
  if grep -q "failed" <<< "$lines"; then echo "LO VE      $t"
  elif grep -q "passed" <<< "$lines"; then echo "NO LO VE   $t"
  else echo "SIN CORRER $t"; fi
done
