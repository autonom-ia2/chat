<script setup>
import { computed, onBeforeUnmount, ref, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import Logo from 'next/icon/Logo.vue';
import ForkDica from './ForkDica.vue';

// Botão de recolher do menu novo (#1617). Desde #3661 fica no topo, ao lado do nome da conta (o ForkSidebarNav o
// leva para lá por Teleport): aberto, ícone "Recolher menu"; recolhido, é o símbolo da marca, que vira o ícone de
// abrir ao passar o mouse ou com o foco. É sempre o mesmo botão, então o foco fica nele ao alternar. O atalho
// Ctrl/Cmd+\ aparece na dica.
const props = defineProps({
  recolhido: { type: Boolean, default: false },
  controla: { type: String, required: true },
  tema: { type: Object, required: true },
  // Recolher sozinho (#1781): 1 = barra cheia, 0 = sem barra. Com movimento reduzido a barra fica parada.
  progresso: { type: Number, default: 0 },
  semAnimacao: { type: Boolean, default: false },
});

const emit = defineEmits(['alternar']);

const { t } = useI18n();
const ehMac =
  typeof navigator !== 'undefined' &&
  (navigator.userAgentData?.platform || navigator.platform || '').includes(
    'Mac'
  );
const tecla = ehMac ? '⌘ \\' : 'Ctrl \\';

const rotulo = computed(() =>
  t(props.recolhido ? 'FORK_SIDEBAR.ABRIR_MENU' : 'FORK_SIDEBAR.RECOLHER')
);
const textoDaDica = computed(() =>
  t('FORK_SIDEBAR.ACAO_COM_ATALHO', { acao: rotulo.value, tecla })
);

const idDaDica = `fork-dica-recolher-${useId()}`;
const botao = ref(null);
const retangulo = ref({ top: 0, left: 0, bottom: 0, right: 0 });
const dicaVisivel = ref(false);
let relogio = null;
const mostrar = () => {
  clearTimeout(relogio);
  relogio = setTimeout(() => {
    const caixa = botao.value?.getBoundingClientRect();
    if (caixa) retangulo.value = caixa;
    dicaVisivel.value = true;
  }, 300);
};
const esconder = () => {
  clearTimeout(relogio);
  dicaVisivel.value = false;
};
onBeforeUnmount(() => clearTimeout(relogio));

const alternar = () => {
  esconder();
  emit('alternar');
};
</script>

<template>
  <div class="max-md:hidden flex-shrink-0">
    <button
      ref="botao"
      type="button"
      data-recolher-menu
      :aria-expanded="!recolhido"
      :aria-controls="controla"
      :aria-label="rotulo"
      :aria-describedby="idDaDica"
      class="group relative flex items-center justify-center size-11 rounded-xl transition-colors duration-150 motion-reduce:transition-none"
      :class="[tema.foco, tema.textoFilho, tema.passar]"
      @click="alternar"
      @mouseenter="mostrar"
      @mouseleave="esconder"
      @focus="mostrar"
      @blur="esconder"
      @keydown.esc="esconder"
    >
      <template v-if="recolhido">
        <!-- Tela de toque não tem "passar o mouse": lá o ícone de abrir fica sempre visível. -->
        <Logo
          class="size-8 object-contain group-hover:hidden group-focus-visible:hidden [@media(hover:none)]:hidden"
        />
        <span
          class="hidden size-5 i-lucide-panel-left-open group-hover:block group-focus-visible:block [@media(hover:none)]:block"
          aria-hidden="true"
        />
      </template>
      <span
        v-else
        class="size-5 i-lucide-panel-left-close"
        aria-hidden="true"
      />
      <span
        v-if="!recolhido && progresso > 0"
        data-barra-recolher
        aria-hidden="true"
        class="absolute bottom-1 h-0.5 overflow-hidden rounded-full pointer-events-none inset-x-2"
        :class="tema.trilho"
      >
        <span
          class="block h-full origin-left rtl:origin-right"
          :class="[
            tema.progresso,
            semAnimacao ? '' : 'transition-transform duration-100 ease-linear',
          ]"
          :style="{ transform: `scaleX(${semAnimacao ? 1 : progresso})` }"
        />
      </span>
    </button>
    <ForkDica
      :id="idDaDica"
      :texto="textoDaDica"
      :visivel="dicaVisivel"
      :retangulo="retangulo"
    />
  </div>
</template>
