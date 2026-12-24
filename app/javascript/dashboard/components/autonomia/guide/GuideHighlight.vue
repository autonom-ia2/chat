<script setup>
import { ref, computed, watch, onBeforeUnmount } from 'vue';
import { useGuideHighlight } from 'dashboard/store/modules/guideHighlight';
import { acharDestaque, botoesQueAbrem } from 'dashboard/helper/destaqueDoGuia';

// Guia da Plataforma V2 — draws a pulsing ring + "é aqui" balloon anchored to a DOM element after the
// guide navigates. READ-ONLY: the overlay is pointer-events-none (never blocks/clicks for the user).
// Auto-dismiss on any click, Escape, or timeout; follows the element on scroll/resize.
const PAD = 6; // gap around the element
const BORDA = 4; // o anel nunca encosta na borda da janela
const BALAO = 44; // altura do balão com a folga
const MEIO_BALAO = 60;
const GLOW =
  '0 0 0 4px rgba(39,129,246,0.30), 0 0 22px 6px rgba(39,129,246,0.55)';
const TIMEOUT_MS = 8000;
const ACIMA = '👇';
const ABAIXO = '👆';
const POLL_MS = 120;
const POLL_MAX = 60; // ~7.2s — gives data-heavy screens (reports/campaigns/CRM) time to render the target

const { state, clear } = useGuideHighlight();

const box = ref(null); // { top, left, width, height } in viewport px
const lugar = ref('acima'); // acima | abaixo | dentro

let targetEl = null;
// O nome do destaque, quando o elemento apontado é só o botão que o mostra.
let escondido = null;
let pollTimer = null;
let dismissTimer = null;
let settleTimer = null;
let resizeObs = null;
let listening = false;
// Declared up-front (real impl assigned below) so compute()/handlers can reference it without a
// use-before-define on the compute↔stop↔detach↔handlers cycle.
let stop = () => {};
let start = () => {};

const compute = () => {
  if (!targetEl || targetEl.offsetParent === null) {
    stop();
    return;
  }
  const r = targetEl.getBoundingClientRect();
  // Alvo maior que a janela: o anel abraça só a parte à vista, e o balão fica dentro dele.
  const cobre = r.top < BORDA && r.bottom > window.innerHeight - BORDA;
  const passaDoFim =
    r.top < window.innerHeight && r.bottom > window.innerHeight;
  const topo = cobre ? BORDA : r.top - PAD;
  const fim = cobre || passaDoFim ? window.innerHeight - BORDA : r.bottom + PAD;
  box.value = {
    top: topo,
    left: r.left - PAD,
    width: r.width + PAD * 2,
    height: fim - topo,
  };
  if (r.top > 84) lugar.value = 'acima';
  else lugar.value = fim + BALAO > window.innerHeight ? 'dentro' : 'abaixo';
};

const onScrollResize = () => compute();
const noBotaoQueAbre = target => escondido && targetEl?.contains(target);
// Mexer no Guia (ler os passos) não apaga o "é aqui".
const noGuia = target => Boolean(target?.closest?.('[data-guia-na-tela]'));
const onPointerDown = ({ target }) => {
  if (!noBotaoQueAbre(target) && !noGuia(target)) stop();
};
// Acionou o botão que abre o menu (mouse, toque ou teclado): o "é aqui" segue
// para o que aparecer, o item ou o próximo botão do caminho.
const onClick = ({ target }) => {
  if (noBotaoQueAbre(target)) start(escondido, botoesQueAbrem(escondido));
};
const onKeydown = e => {
  if (e.key === 'Escape') stop();
};

const attach = () => {
  if (listening) return;
  listening = true;
  window.addEventListener('scroll', onScrollResize, true);
  window.addEventListener('resize', onScrollResize);
  window.addEventListener('pointerdown', onPointerDown, true);
  window.addEventListener('click', onClick, true);
  window.addEventListener('keydown', onKeydown, true);
  // Reposition when the page reflows after the highlight shows (e.g. async data loads shift layout).
  if (typeof ResizeObserver !== 'undefined') {
    resizeObs = new ResizeObserver(() => compute());
    resizeObs.observe(document.body);
  }
};

const detach = () => {
  if (!listening) return;
  listening = false;
  window.removeEventListener('scroll', onScrollResize, true);
  window.removeEventListener('resize', onScrollResize);
  window.removeEventListener('pointerdown', onPointerDown, true);
  window.removeEventListener('click', onClick, true);
  window.removeEventListener('keydown', onKeydown, true);
  if (resizeObs) {
    resizeObs.disconnect();
    resizeObs = null;
  }
};

stop = () => {
  if (pollTimer) {
    clearInterval(pollTimer);
    pollTimer = null;
  }
  if (dismissTimer) {
    clearTimeout(dismissTimer);
    dismissTimer = null;
  }
  if (settleTimer) {
    clearTimeout(settleTimer);
    settleTimer = null;
  }
  detach();
  targetEl = null;
  escondido = null;
  box.value = null;
  clear();
};

start = (anchor, jaVistos) => {
  stop();
  if (!anchor) return;
  let tries = 0;
  pollTimer = setInterval(() => {
    tries += 1;
    const achado = acharDestaque(anchor, jaVistos);
    if (achado) {
      const el = achado.elemento;
      clearInterval(pollTimer);
      pollTimer = null;
      targetEl = el;
      escondido = achado.abre ? anchor : null;
      try {
        const cabe = el.getBoundingClientRect().height < window.innerHeight;
        el.scrollIntoView({
          block: cabe ? 'center' : 'start',
          behavior: 'smooth',
        });
      } catch (e) {
        // noop — scrollIntoView unsupported/edge
      }
      compute();
      if (!box.value) return;
      attach();
      settleTimer = setTimeout(compute, 350); // recompute after smooth scroll settles
      dismissTimer = setTimeout(stop, TIMEOUT_MS);
    } else if (tries >= POLL_MAX) {
      stop(); // element never appeared — clear timers + store state, no stale anchor left behind
    }
  }, POLL_MS);
};

const ringStyle = computed(() =>
  box.value
    ? {
        top: `${box.value.top}px`,
        left: `${box.value.left}px`,
        width: `${box.value.width}px`,
        height: `${box.value.height}px`,
      }
    : {}
);

const balloonStyle = computed(() => {
  if (!box.value) return {};
  const meio = box.value.left + box.value.width / 2;
  const left = `${Math.max(
    MEIO_BALAO,
    Math.min(meio, window.innerWidth - MEIO_BALAO)
  )}px`;
  if (lugar.value === 'acima') {
    return {
      left,
      top: `${box.value.top - 8}px`,
      transform: 'translate(-50%, -100%)',
    };
  }
  const base =
    lugar.value === 'dentro'
      ? Math.max(box.value.top, 0)
      : box.value.top + box.value.height;
  return { left, top: `${base + 8}px`, transform: 'translateX(-50%)' };
});

watch(
  () => state.nonce,
  () => start(state.anchor)
);

onBeforeUnmount(stop);
</script>

<template>
  <div class="fixed inset-0 z-[10000] pointer-events-none">
    <template v-if="box">
      <div
        class="absolute rounded-xl border-2 border-n-blue-9/60 animate-ping"
        :style="ringStyle"
      />
      <div
        class="absolute rounded-xl border-[3px] border-n-blue-9 animate-pulse"
        :style="{ ...ringStyle, boxShadow: GLOW }"
      />
      <div
        class="absolute bg-n-blue-9 text-white text-xs font-semibold px-3 py-1.5 rounded-lg shadow-lg whitespace-nowrap"
        :style="balloonStyle"
      >
        {{ lugar === 'abaixo' ? ABAIXO : ACIMA }}
        {{ $t('AUTONOMIA_GUIDE.HIGHLIGHT_HERE') }}
      </div>
    </template>
  </div>
</template>
