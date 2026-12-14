<script setup>
// #3408 — o painel "Buscar mensagens" da conversa aberta, como no WhatsApp Web: no computador, uma coluna à direita da
// conversa; no celular, a tela inteira, com a seta de voltar. A pessoa digita, vê as mensagens desta conversa que têm as
// palavras e toca numa para a conversa ir até ela. Nenhum estado sem saída: sem resultado oferece buscar em todas as
// conversas; sem internet tenta de novo sozinho; erro do servidor oferece "Tentar de novo".
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useDebounceFn, useIntersectionObserver } from '@vueuse/core';
import { ESPERA_DA_DIGITACAO_MS } from 'dashboard/components-next/Conversation/ListaDeConversas/busca/buscaDaLista';
import NextButton from 'dashboard/components-next/button/Button.vue';
import MensagemAchada from './MensagemAchada.vue';
import {
  ESTADOS,
  MAXIMO_DE_CARACTERES,
  letrasQueFaltam,
  useBuscaNaConversa,
} from './useBuscaNaConversa';

defineProps({
  nomeDoContato: { type: String, default: '' },
  noCelular: { type: Boolean, default: false },
});

const emit = defineEmits(['ir', 'buscarEmTodas']);

// Botão de ícone com o alvo de toque de 44 px (o desenho continua com 40).
const ALVO = "relative after:absolute after:-inset-0.5 after:content-['']";

const { t } = useI18n();
const {
  texto,
  textoDosResultados,
  resultados,
  estado,
  temMais,
  carregandoMais,
  maisFalhou,
  atual,
  rolagem,
  fechar,
  buscar,
  tentarDeNovo,
  carregarMais,
  marcarAtual,
  guardarRolagem,
} = useBuscaNaConversa();

const campo = ref(null);
const lista = ref(null);
const fimDaLista = ref(null);

const buscarDepoisDeDigitar = useDebounceFn(buscar, ESPERA_DA_DIGITACAO_MS);
watch(texto, buscarDepoisDeDigitar);

useIntersectionObserver(fimDaLista, ([entrada]) => {
  if (entrada?.isIntersecting && !maisFalhou.value) carregarMais();
});

// Reabriu com a lista de antes (celular, depois de ir a uma mensagem): volta à mesma rolagem e ao resultado tocado,
// sem subir o teclado. Abrindo do zero: o campo pronto para digitar.
onMounted(async () => {
  await nextTick();
  if (lista.value) lista.value.scrollTop = rolagem.value;
  const tocado =
    atual.value &&
    lista.value?.querySelector(`[data-resultado="${atual.value}"]`);
  if (tocado) {
    tocado.scrollIntoView({ block: 'center' });
    tocado.focus({ preventScroll: true });
    return;
  }
  campo.value?.focus();
});

onBeforeUnmount(() => guardarRolagem(lista.value?.scrollTop || 0));

const limpar = () => {
  texto.value = '';
  campo.value?.focus();
};

// Fechou pelo X, pela seta ou pelo Esc: o foco volta para a lupa, de onde a pessoa veio.
const fecharEVoltar = async () => {
  fechar();
  await nextTick();
  document.querySelector('[data-lupa-da-conversa]')?.focus();
};

// Esc limpa o texto; com o campo vazio, fecha o painel.
const aoApertarEsc = () => (texto.value ? limpar() : fecharEVoltar());

const ir = id => {
  marcarAtual(id);
  emit('ir', id);
};

const comResultados = computed(() => resultados.value.length > 0);
const faltam = computed(() => letrasQueFaltam(texto.value));
const buscado = computed(() => texto.value.trim());

// O que o leitor de tela fala: o total achado ou o que aconteceu, uma vez, e não a lista inteira a cada letra.
const anuncio = computed(() => {
  if (estado.value === ESTADOS.ACHOU)
    return t(
      'CONVERSA_CANAL.BUSCA.ACHADAS_ARIA',
      { n: resultados.value.length },
      resultados.value.length
    );
  if (estado.value === ESTADOS.NADA)
    return t('CONVERSA_CANAL.BUSCA.NADA', { texto: buscado.value });
  if (estado.value === ESTADOS.SEM_CONEXAO)
    return t('CONVERSA_CANAL.BUSCA.SEM_CONEXAO');
  if (estado.value === ESTADOS.ERRO) return t('CONVERSA_CANAL.BUSCA.ERRO');
  return '';
});
</script>

<template>
  <aside
    data-painel-da-busca
    class="absolute inset-0 z-30 flex flex-col min-h-0 bg-n-surface-1 md:static md:z-auto md:w-[22.5rem] md:flex-shrink-0 md:border-s md:border-n-weak"
    :role="noCelular ? 'dialog' : undefined"
    :aria-modal="noCelular ? 'true' : undefined"
    :aria-label="t('CONVERSA_CANAL.BUSCA.TITULO')"
    @keydown.esc.prevent="aoApertarEsc"
  >
    <header class="flex items-center flex-shrink-0 gap-2 px-3 h-14">
      <NextButton
        type="button"
        :data-fechar-busca="!noCelular || undefined"
        :data-voltar-da-busca="noCelular || undefined"
        :icon="noCelular ? 'i-lucide-arrow-left' : 'i-lucide-x'"
        :class="ALVO"
        :aria-label="
          noCelular
            ? t('CONVERSA_CANAL.BUSCA.VOLTAR')
            : t('CONVERSA_CANAL.BUSCA.FECHAR')
        "
        slate
        ghost
        @click="fecharEVoltar"
      />
      <h2 class="m-0 text-base font-medium text-n-slate-12">
        {{ t('CONVERSA_CANAL.BUSCA.TITULO') }}
      </h2>
    </header>

    <div class="flex-shrink-0 px-3 pb-3">
      <label
        class="flex items-center gap-2 px-3 h-11 rounded-lg bg-n-alpha-1 outline outline-1 outline-n-weak focus-within:outline-n-brand"
      >
        <span
          class="flex-shrink-0 size-4 text-n-slate-11"
          :class="
            estado === ESTADOS.BUSCANDO
              ? 'i-lucide-loader-circle animate-spin'
              : 'i-lucide-search'
          "
          aria-hidden="true"
        />
        <input
          ref="campo"
          v-model="texto"
          type="search"
          data-campo-da-busca-na-conversa
          autocomplete="off"
          enterkeyhint="search"
          :maxlength="MAXIMO_DE_CARACTERES"
          class="flex-1 min-w-0 !h-auto !p-0 !m-0 text-sm !bg-transparent !border-0 !rounded-none !shadow-none !outline-none appearance-none text-n-slate-12 placeholder:text-n-slate-11 [&::-webkit-search-cancel-button]:hidden"
          :placeholder="t('CONVERSA_CANAL.BUSCA.CAMPO')"
          :aria-label="t('CONVERSA_CANAL.BUSCA.CAMPO_ARIA')"
        />
        <button
          v-if="texto"
          type="button"
          data-limpar-busca-na-conversa
          class="relative flex items-center justify-center flex-shrink-0 p-0 border-0 rounded-full size-6 bg-n-alpha-2 text-n-slate-11 hover:text-n-slate-12 after:absolute after:-inset-2.5 after:content-['']"
          :aria-label="t('CONVERSA_CANAL.BUSCA.LIMPAR')"
          @click="limpar"
        >
          <span class="i-lucide-x size-3.5" aria-hidden="true" />
        </button>
      </label>
    </div>

    <p class="sr-only" role="status">{{ anuncio }}</p>

    <div
      v-if="estado === ESTADOS.SEM_CONEXAO"
      data-busca-sem-conexao
      class="flex items-center flex-shrink-0 gap-2 px-4 py-2 mx-3 mb-2 text-sm rounded-lg bg-n-amber-3 text-n-amber-12"
    >
      <span class="flex-shrink-0 i-lucide-wifi-off size-4" aria-hidden="true" />
      {{ t('CONVERSA_CANAL.BUSCA.SEM_CONEXAO') }}
    </div>

    <div ref="lista" class="flex-1 min-h-0 overflow-y-auto">
      <p
        v-if="estado === ESTADOS.INICIAL"
        data-busca-inicial
        class="px-8 pt-10 m-0 text-sm text-center text-n-slate-11"
      >
        {{
          nomeDoContato
            ? t('CONVERSA_CANAL.BUSCA.INICIAL_COM', { nome: nomeDoContato })
            : t('CONVERSA_CANAL.BUSCA.INICIAL')
        }}
      </p>

      <p
        v-else-if="estado === ESTADOS.POUCAS"
        data-busca-poucas
        class="px-8 pt-10 m-0 text-sm text-center text-n-slate-11"
      >
        {{ t('CONVERSA_CANAL.BUSCA.POUCAS', { n: faltam }, faltam) }}
      </p>

      <p
        v-else-if="estado === ESTADOS.BUSCANDO && !comResultados"
        class="px-8 pt-10 m-0 text-sm text-center text-n-slate-11"
      >
        {{ t('CONVERSA_CANAL.BUSCA.BUSCANDO') }}
      </p>

      <div
        v-else-if="estado === ESTADOS.ERRO"
        data-busca-erro
        class="flex flex-col items-center gap-3 px-8 pt-10 text-center"
      >
        <span
          class="i-lucide-cloud-off size-8 text-n-slate-10"
          aria-hidden="true"
        />
        <p class="m-0 text-sm font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.BUSCA.ERRO') }}
        </p>
        <p class="m-0 text-sm text-n-slate-11">
          {{ t('CONVERSA_CANAL.BUSCA.ERRO_DICA') }}
        </p>
        <NextButton
          type="button"
          data-tentar-busca-de-novo
          icon="i-lucide-refresh-cw"
          :label="t('CONVERSA_CANAL.BUSCA.TENTAR')"
          class="min-h-11"
          slate
          faded
          @click="tentarDeNovo"
        />
      </div>

      <div
        v-else-if="estado === ESTADOS.NADA"
        data-busca-nada
        class="flex flex-col items-center gap-3 px-8 pt-10 text-center"
      >
        <span
          class="i-lucide-search-x size-8 text-n-slate-10"
          aria-hidden="true"
        />
        <p class="m-0 text-sm font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.BUSCA.NADA', { texto: buscado }) }}
        </p>
        <p class="m-0 text-sm text-n-slate-11">
          {{ t('CONVERSA_CANAL.BUSCA.NADA_DICA') }}
        </p>
        <NextButton
          type="button"
          data-buscar-em-todas
          icon="i-lucide-messages-square"
          :label="t('CONVERSA_CANAL.BUSCA.EM_TODAS')"
          class="min-h-11"
          slate
          faded
          @click="emit('buscarEmTodas', buscado)"
        />
      </div>

      <template v-if="comResultados && estado !== ESTADOS.ERRO">
        <MensagemAchada
          v-for="mensagem in resultados"
          :key="mensagem.id"
          :data-resultado="mensagem.id"
          :mensagem="mensagem"
          :nome-do-contato="nomeDoContato"
          :busca="textoDosResultados"
          :atual="mensagem.id === atual"
          @ir="ir"
        />
        <div
          ref="fimDaLista"
          class="flex flex-col items-center gap-2 px-4 py-4 text-xs text-center text-n-slate-11"
        >
          <template v-if="carregandoMais">
            {{ t('CONVERSA_CANAL.BUSCA.CARREGANDO_MAIS') }}
          </template>
          <template v-else-if="maisFalhou">
            <span>{{ t('CONVERSA_CANAL.BUSCA.MAIS_FALHOU') }}</span>
            <NextButton
              type="button"
              data-tentar-mais-de-novo
              :label="t('CONVERSA_CANAL.BUSCA.TENTAR')"
              class="min-h-11"
              slate
              link
              @click="carregarMais"
            />
          </template>
          <template v-else-if="!temMais">
            {{ t('CONVERSA_CANAL.BUSCA.FIM', { texto: textoDosResultados }) }}
          </template>
        </div>
      </template>
    </div>
  </aside>
</template>
