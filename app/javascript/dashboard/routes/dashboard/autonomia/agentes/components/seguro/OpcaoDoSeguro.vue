<script setup>
import { computed, ref, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import { FALTA } from '../../utils/seguroDoCliente';
import AgenteBotao from '../AgenteBotao.vue';
import FerramentaInterruptor from '../pagina/ferramentas/FerramentaInterruptor.vue';

// #4066 — a opção "Responder sobre o seguro do cliente". Na criação (`cartao`), só o interruptor e uma frase: o que faltar
// fica para depois de começar (components/seguro/FaltaUmPasso). Na página do agente, a linha dos blocos: ligada e pronta diz
// onde funciona, com "Testar"; ligada com algo faltando mostra um passo e o botão dele. Quem não pode dar o passo só lê.
const props = defineProps({
  nome: { type: String, required: true },
  // O de useSeguroDoCliente: { ligado, atende_no, do_celular, ... }.
  seguro: { type: Object, required: true },
  falta: { type: String, default: '' },
  cartao: { type: Boolean, default: false },
  podeGerenciar: { type: Boolean, default: true },
  podeResolver: { type: Boolean, default: true },
  // O único canal oficial da conta, para o botão dizer o nome dele.
  canal: { type: String, default: '' },
});

const emit = defineEmits(['alternar', 'resolver', 'testar']);

const { t } = useI18n();
const NS = 'AGENTS.JORNADA.SEGURO_DO_CLIENTE';
const tituloId = `seguro-${useId()}`;
const titulo = ref(null);

const valores = computed(() => ({ nome: props.nome, canal: props.canal }));
const mostraPasso = computed(
  () =>
    !props.cartao &&
    Boolean(props.falta) &&
    props.podeGerenciar &&
    props.podeResolver
);
const funcionando = computed(() => props.seguro.ligado && !props.falta);

const passo = computed(() => {
  if (props.falta === FALTA.SEGUROS) {
    return { texto: t(`${NS}.PASSO.SEGUROS`), acao: 'SEGUROS_ACAO' };
  }
  if (props.falta === FALTA.CANAL) {
    return {
      texto: t(`${NS}.PASSO.CANAL`, valores.value),
      acao: props.canal ? 'CANAL_ACAO' : 'CANAL_ESCOLHER',
    };
  }
  return {
    texto: props.seguro.do_celular
      ? t(`${NS}.PASSO.CONECTAR_CELULAR`)
      : t(`${NS}.PASSO.CONECTAR`),
    acao: 'CONECTAR_ACAO',
  };
});

// Na criação o canal ainda vai ser escolhido (Comece): `canal` faltando não é assunto daqui.
const fraseDoCartao = () => {
  if (props.falta === FALTA.SEGUROS) return t(`${NS}.DEPOIS.SEGUROS`);
  if (props.falta === FALTA.CONECTAR) {
    return props.seguro.do_celular
      ? t(`${NS}.DEPOIS.CONECTAR_CELULAR`)
      : t(`${NS}.DEPOIS.CONECTAR`);
  }
  return t(`${NS}.O_QUE_FAZ`, valores.value);
};

const frase = computed(() => {
  if (!props.seguro.ligado) {
    return props.podeGerenciar
      ? t(`${NS}.O_QUE_FAZ`, valores.value)
      : t(`${NS}.DESLIGADO`);
  }
  if (props.cartao) return fraseDoCartao();
  if (funcionando.value) {
    return t(`${NS}.LIGADA`, { canal: props.seguro.atende_no.nome });
  }
  return mostraPasso.value ? t(`${NS}.PARADA`) : t(`${NS}.PARADA_SO_VER`);
});

// Depois de resolver, o botão do passo some: o foco vem para o título, com a opção inteira à vista.
const focar = () => {
  titulo.value?.focus({ preventScroll: true });
  titulo.value?.scrollIntoView?.({ block: 'center' });
};
defineExpose({ focar });
</script>

<template>
  <section
    data-opcao-seguro
    :aria-labelledby="tituloId"
    class="flex flex-col gap-4"
    :class="
      cartao
        ? 'p-4 rounded-2xl bg-n-solid-1 shadow-sm ring-1 ring-inset ring-n-weak'
        : 'p-5'
    "
  >
    <div class="flex items-start gap-3">
      <span
        v-if="!cartao"
        class="grid rounded-lg place-items-center size-9 shrink-0 bg-n-alpha-2"
        aria-hidden="true"
      >
        <span class="i-lucide-shield-check size-5 text-n-slate-11" />
      </span>
      <div
        class="flex flex-col flex-1 min-w-0"
        :class="cartao ? 'gap-2' : 'gap-1'"
      >
        <h3
          :id="tituloId"
          ref="titulo"
          tabindex="-1"
          class="m-0 font-semibold rounded focus:outline-none focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          :class="
            cartao ? 'text-base text-n-slate-12' : 'text-sm text-n-slate-11'
          "
        >
          {{ t(`${NS}.TITULO`) }}
        </h3>
        <div class="flex flex-wrap items-center gap-x-3">
          <p
            data-frase
            role="status"
            class="m-0 text-sm"
            :class="[
              cartao && !falta ? 'text-n-slate-11' : 'text-n-slate-12',
              mostraPasso ? 'font-medium' : '',
            ]"
          >
            {{ frase }}
          </p>
          <button
            v-if="!cartao && funcionando && podeGerenciar"
            type="button"
            data-testar-seguro
            class="p-0 -my-3 text-sm font-semibold underline min-h-11 text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="emit('testar', t(`${NS}.PERGUNTA`))"
          >
            {{ t(`${NS}.TESTAR`) }}
          </button>
        </div>
      </div>
      <FerramentaInterruptor
        v-if="podeGerenciar"
        class="-me-1 -mb-3"
        :class="cartao ? '-mt-2.5' : '-mt-3'"
        :ligado="seguro.ligado"
        :rotulo="t(`${NS}.TITULO`)"
        @alternar="emit('alternar', $event)"
      />
    </div>
    <div
      v-if="mostraPasso"
      data-passo
      class="flex flex-col gap-3 p-4 rounded-xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6 sm:flex-row sm:items-center sm:ms-12"
    >
      <p class="flex-1 m-0 text-sm font-medium text-n-slate-12">
        {{ passo.texto }}
      </p>
      <AgenteBotao
        data-resolver
        class="shrink-0 max-sm:w-full"
        @click="emit('resolver')"
      >
        {{ t(`${NS}.PASSO.${passo.acao}`, valores) }}
      </AgenteBotao>
    </div>
  </section>
</template>
