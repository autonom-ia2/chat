<script setup>
import { computed, nextTick, ref, useId } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';
import TeleportWithDirection from 'dashboard/components-next/TeleportWithDirection.vue';

// O diálogo da casa (#2308, especificação 9), uma anatomia só: quadrado de 44 px com ícone por tipo, título,
// explicação, risco opcional e o rodapé (à direita no computador; empilhado, na largura toda, no celular, com o
// seguro em cima, como no mockup). Cuidado = âmbar com ação azul; destrutivo = ruby com ação vermelha; aviso = cinza,
// só com o botão de fechar (a folha dos canais). O <dialog> modal deixa o resto inerte (foco preso); o botão seguro
// tem o foco inicial e responde ao Esc; ao fechar, o foco volta a quem abriu ou, se ele sumiu (o cartão apagado), ao
// `focoDeReserva`. Com `fechaNaAcao` desligado, a ação não fecha: quem usa grava, marca `ocupado` (o rótulo vira
// `acaoOcupada`, e seguro, Esc e um segundo clique ficam travados) e chama fechar() no fim.
const props = defineProps({
  tipo: {
    type: String,
    default: 'cuidado',
    validator: valor => ['cuidado', 'destrutivo', 'aviso'].includes(valor),
  },
  icone: { type: String, default: '' },
  titulo: { type: String, required: true },
  texto: { type: String, default: '' },
  risco: { type: String, default: '' },
  seguro: { type: String, required: true },
  acao: { type: String, default: '' },
  // Mesmo rótulo, só o estado muda (especificação 9): "Mover as pessoas e apagar" espera o destino.
  acaoDesabilitada: { type: Boolean, default: false },
  fechaNaAcao: { type: Boolean, default: true },
  ocupado: { type: Boolean, default: false },
  acaoOcupada: { type: String, default: '' },
  // Seletor de um alvo estável (o título da página) para quando quem abriu some.
  focoDeReserva: { type: String, default: '' },
  // Seletor, dentro do diálogo, do campo que recebe o foco quando ele é aberto de novo já aberto (o destino do apagar).
  focoAoReabrir: { type: String, default: '' },
  // O seguro é o botão cheio (azul) e a ação, só texto: quando a ação perde trabalho e ficar é o caminho certo
  // ("Ficar e salvar" contra "Sair sem salvar", #3669).
  seguroPrincipal: { type: Boolean, default: false },
});

const emit = defineEmits(['seguro', 'acao']);

const id = useId();
const dialogo = ref(null);
const botaoSeguro = ref(null);
const cabecalho = ref(null);
let gatilho = null;

const destrutivo = computed(() => props.tipo === 'destrutivo');
const ESTILO = {
  cuidado: {
    icone: 'i-lucide-triangle-alert',
    tom: 'bg-n-amber-3 text-n-amber-11',
  },
  destrutivo: { icone: 'i-lucide-trash-2', tom: 'bg-n-ruby-3 text-n-ruby-11' },
  aviso: { icone: 'i-lucide-info', tom: 'bg-n-alpha-2 text-n-slate-11' },
};
// Com o seguro como principal, o ícone avisa (âmbar) em vez de alarmar (ruby): ficar é o caminho certo.
const estilo = computed(() =>
  props.seguroPrincipal && props.tipo === 'destrutivo'
    ? { ...ESTILO.destrutivo, tom: 'bg-n-amber-3 text-n-amber-11' }
    : ESTILO[props.tipo]
);

const focarTitulo = () => cabecalho.value?.focus();

// Abrir de novo com ele aberto (o apagar que volta a perguntar) troca o conteúdo: o foco vai ao campo marcado ou, sem
// ele, ao título, para o leitor de tela dizer o que mudou (revisão do #2308, rodada 4).
const reabrir = async () => {
  await nextTick();
  const campo =
    props.focoAoReabrir && dialogo.value?.querySelector(props.focoAoReabrir);
  if (campo) campo.focus();
  else focarTitulo();
};

const abrir = async () => {
  if (dialogo.value?.open) {
    await reabrir();
    return;
  }
  gatilho = document.activeElement;
  dialogo.value?.showModal?.();
  await nextTick();
  botaoSeguro.value?.$el?.focus();
  // O foco no botão rola a caixa até ele; a leitura começa pelo título (#4084).
  if (dialogo.value) dialogo.value.scrollTop = 0;
};

const fechar = async () => {
  dialogo.value?.close?.();
  const quemAbriu = gatilho;
  gatilho = null;
  quemAbriu?.focus?.();
  if (!props.focoDeReserva) return;
  await nextTick();
  if (!quemAbriu?.isConnected)
    document.querySelector(props.focoDeReserva)?.focus();
};

const escolher = evento => {
  if (props.ocupado) return;
  if (evento === 'acao') {
    if (props.fechaNaAcao) fechar();
    emit('acao');
    return;
  }
  fechar();
  emit('seguro');
};

// O Esc dispara "cancel" no <dialog>: vira a ação segura (e não faz nada enquanto grava).
const aoCancelar = evento => {
  evento.preventDefault();
  escolher('seguro');
};

// No Chrome, um segundo Esc sem "cancel" atendido fecha o <dialog> direto (close watcher). Enquanto grava, o Esc
// para no teclado e não chega a ele.
const aoEsc = evento => {
  if (props.ocupado) evento.preventDefault();
};

const verOFim = () =>
  dialogo.value?.scrollTo?.({
    top: dialogo.value.scrollHeight,
    behavior: 'smooth',
  });

defineExpose({ abrir, fechar, focarTitulo, verOFim });
</script>

<template>
  <TeleportWithDirection to="body">
    <dialog
      ref="dialogo"
      :aria-labelledby="`${id}-titulo`"
      :aria-describedby="`${id}-texto`"
      class="end-[var(--guia-ao-lado,0px)] bottom-[var(--guia-embaixo,0px)] w-[calc(100%-var(--guia-ao-lado,0px))] sm:w-[calc(100%-var(--guia-ao-lado,0px)-3rem)] max-h-[calc(100%-var(--guia-embaixo,0px)-2rem)] [@media(max-height:30rem)_and_(max-width:39.99rem)]:max-h-[calc(100%-var(--guia-embaixo,0px))] p-0 bg-transparent max-w-md rounded-2xl shadow-xl backdrop:bg-n-alpha-black1 max-sm:m-0 max-sm:mt-auto max-sm:max-w-none max-sm:rounded-b-none"
      @cancel="aoCancelar"
      @keydown.esc="aoEsc"
    >
      <div
        class="flex flex-col gap-4 p-6 [@media(max-height:30rem)_and_(max-width:39.99rem)]:pt-4 rounded-2xl max-sm:rounded-b-none bg-n-solid-1"
      >
        <span
          class="grid place-items-center size-11 rounded-xl [@media(max-height:30rem)]:hidden"
          :class="estilo.tom"
        >
          <span
            class="size-5"
            :class="icone || estilo.icone"
            aria-hidden="true"
          />
        </span>
        <h2
          :id="`${id}-titulo`"
          ref="cabecalho"
          tabindex="-1"
          class="m-0 text-lg font-semibold leading-snug outline-none text-n-slate-12"
        >
          {{ titulo }}
        </h2>
        <div :id="`${id}-texto`" class="flex flex-col gap-2">
          <p v-if="texto" class="m-0 text-[0.9375rem] text-n-slate-11">
            {{ texto }}
          </p>
          <p
            v-if="risco"
            data-risco
            class="flex items-start gap-2 m-0 text-sm text-n-slate-12"
          >
            <span
              class="i-lucide-triangle-alert size-4 mt-0.5 shrink-0 text-n-amber-11"
              aria-hidden="true"
            />
            {{ risco }}
          </p>
          <slot />
        </div>
        <!-- Preso no pé da caixa: os botões ficam à vista quando o texto não cabe. No celular deitado, com os passos do
             Guia embaixo, prendê-los não deixaria lugar para ler, e eles vêm depois do texto (#4084). -->
        <div
          class="sticky [@media(max-height:30rem)_and_(max-width:47.99rem)]:static bottom-0 z-10 flex flex-col gap-2 px-6 pt-4 pb-6 -mx-6 -mt-4 -mb-6 [@media(max-height:30rem)_and_(max-width:47.99rem)]:mb-0 bg-gradient-to-t from-n-solid-1 from-[length:calc(100%-1rem)] to-transparent rounded-b-2xl max-sm:rounded-b-none sm:flex-row sm:flex-wrap sm:justify-end [@media(max-height:30rem)]:flex-row [@media(max-height:30rem)]:flex-wrap [@media(max-height:30rem)]:justify-end [@media(max-height:30rem)]:pb-3"
        >
          <Button
            ref="botaoSeguro"
            data-seguro
            type="button"
            :label="seguro"
            :disabled="ocupado"
            :color="seguroPrincipal ? 'blue' : 'slate'"
            :variant="seguroPrincipal ? 'solid' : 'faded'"
            class="max-sm:w-full max-sm:!h-12 min-h-11 [@media(max-height:30rem)]:!w-auto [@media(max-height:30rem)]:!h-11"
            @click="escolher('seguro')"
          />
          <Button
            v-if="acao"
            data-acao
            type="button"
            :label="ocupado && acaoOcupada ? acaoOcupada : acao"
            :color="destrutivo ? 'ruby' : 'blue'"
            :variant="seguroPrincipal ? 'ghost' : undefined"
            :disabled="acaoDesabilitada || ocupado"
            :aria-busy="ocupado || undefined"
            class="max-sm:w-full max-sm:!h-12 min-h-11 [@media(max-height:30rem)]:!w-auto [@media(max-height:30rem)]:!h-11"
            @click="escolher('acao')"
          />
        </div>
        <!-- Com os botões depois do texto, o fim que some aos poucos mostra que tem mais. -->
        <div
          aria-hidden="true"
          class="hidden [@media(max-height:30rem)_and_(max-width:47.99rem)]:block sticky bottom-0 z-10 shrink-0 h-4 -mx-6 -mt-4 -mb-6 bg-gradient-to-t from-n-solid-1 to-transparent pointer-events-none"
        />
      </div>
    </dialog>
  </TeleportWithDirection>
</template>
