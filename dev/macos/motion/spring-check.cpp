// Link against the actual selected hyprutils implementation, not a copy.
#include <hyprutils/animation/Spring.hpp>

#include <array>
#include <cmath>
#include <iostream>
#include <stdexcept>
#include <vector>

static void check(const char* name, const std::vector<float>& cadence) {
  const Hyprutils::Animation::SSpringCurve spring{.stiffness = 2500, .damping = 100, .mass = 1};
  float value = 0, velocity = 0, elapsed = 0, previous = 0, maxError = 0;
  size_t frame = 0;
  for (; elapsed < 1; frame++) {
    const float dt = cadence[frame % cadence.size()];
    Hyprutils::Animation::advanceSpring(value, velocity, spring, std::chrono::duration<float>(dt));
    elapsed += dt;
    const float expected = 1 - (1 + 50 * elapsed) * std::exp(-50 * elapsed);
    maxError = std::max(maxError, std::abs(value - expected));
    if (!std::isfinite(value) || !std::isfinite(velocity) || value < previous - 1e-6F || value > 1 + 1e-6F)
      throw std::runtime_error("rest-to-goal motion must be finite, monotonic, and without overshoot");
    if (maxError > 2e-6F)
      throw std::runtime_error("variable-step integration drifted from the analytic critical spring");
    previous = value;
    if (std::abs(1 - value) <= spring.valueEpsilon && std::abs(velocity) <= spring.velocityEpsilon)
      break;
  }
  if (elapsed > 0.301F)
    throw std::runtime_error("rest-to-goal spring did not settle inside 300ms");
  std::cout << name << ',' << elapsed * 1000 << ',' << frame + 1 << ',' << maxError << '\n';
}

int main() {
  std::cout << "cadence,settled_ms,steps,max_normalized_error\n";
  check("30Hz", {1.F / 30});
  check("60Hz", {1.F / 60});
  check("90Hz", {1.F / 90});
  check("120Hz", {1.F / 120});
  check("144Hz", {1.F / 144});
  check("240Hz", {1.F / 240});
  check("irregular", {.006F, .018F, .009F, .032F, .011F});
}
