<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useElementSize } from '@vueuse/core';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { semPontoSolto } from '../../../carteira/semPontoSolto';

// #4148 — por que o agente passou a pergunta sobre o seguro, no alto da
// conversa: uma frase, o seguro de que ela fala (quando há um) e o botão que
// resolve. Resolvido, a faixa diz que o agente vai responder, com "Desfazer".
// Passadas as 24 horas do WhatsApp, ela não promete isso: o botão é o do modelo
// de mensagem, que chama o cliente de volta, ou o de criar o primeiro. Nos
// outros canais não há modelo: o agente continua quando o cliente escrever.
// Quando quem responde é a pessoa, a faixa repete a pergunta do cliente.
const props = defineProps({
  // 'QUEM' | 'CONFERIR' | 'SEM_SEGURO' | 'SEM_PDF' | 'PDF_DIFERENTE' |
  // 'PDF_NAO_CONFIRMADO' | 'PDF_DE_OUTRO' | 'FALTA_DADO'
  motivo: { type: String, required: true },
  // 'pedindo' | 'pronto' | 'lendo' | 'esperando' | 'falhou' | 'falta'
  estado: { type: String, default: 'pedindo' },
  nome: { type: String, default: '' },
  // O que o cliente perguntou, quando a resposta é da pessoa.
  pergunta: { type: String, default: '' },
  // "Auto · Seguradora Exemplo · Onix 2022"
  seguro: { type: String, default: '' },
  // Em nome de quem o seguro chegou: é o que decide o "É de Marcela". Sem ele,
  // a pessoa vê o seguro antes de responder (`visto`). O PDF, ela vê sempre.
  segurado: { type: String, default: '' },
  visto: { type: Boolean, default: false },
  // Já está na carteira. O que só foi lido de um PDF ainda não tem o que abrir.
  temSeguro: { type: Boolean, default: true },
  // O seguro está no nome de outra pessoa: nenhuma das respostas chama mais.
  outroNome: { type: Boolean, default: false },
  // O CPF do seguro não é o deste cliente. O número não vem para a tela.
  outroDocumento: { type: Boolean, default: false },
  // O PDF que a pessoa mandou não deu para ler.
  naoLeu: { type: Boolean, default: false },
  // Tocou em "Não é": dá para voltar atrás.
  podeDesfazer: { type: Boolean, default: false },
  // Passou o prazo do canal: a resposta espera o cliente escrever.
  foraDoPrazo: { type: Boolean, default: false },
  // O WhatsApp oficial chama o cliente com um modelo. Os outros canais, não.
  porModelo: { type: Boolean, default: true },
  // No Instagram e no Messenger a pessoa pode ter mais dias que o agente.
  podeResponder: { type: Boolean, default: true },
  // Só um modelo de mensagem chama o cliente agora, e ninguém mandou ainda.
  faltaChamar: { type: Boolean, default: false },
  // O modelo que a caixa tem para mandar: 'pronto' | 'em_analise' | 'nenhum'
  modelo: { type: String, default: 'nenhum' },
  podeCriarModelo: { type: Boolean, default: false },
  ocupado: { type: Boolean, default: false },
});
const emit = defineEmits([
  'resolver',
  'ver',
  'naoE',
  'desfazer',
  'tentar',
  'chamar',
  'criarModelo',
]);

const { t } = useI18n();
const ts = (chave, valores = { nome: props.nome }) =>
  t(`SEGURO_COM_A_EQUIPE.${chave}`, valores);

const raiz = ref(null);
// O painel do contato aberto estreita a coluna: a largura da janela não diz isso.
const LARGURA_DE_UMA_LINHA = 640;
const { width } = useElementSize(raiz);
const larga = computed(() => width.value >= LARGURA_DE_UMA_LINHA);

const pedindo = computed(() => props.estado === 'pedindo');
const esperando = computed(() => props.estado === 'esperando');
// Resolvido, e ainda falta chamar o cliente: não acabou.
const chamando = computed(() => esperando.value && props.faltaChamar);
// Sem modelo, ninguém chama o cliente antes de ele escrever.
const soQuandoEscrever = computed(() => props.foraDoPrazo && !props.porModelo);
const DO_MODELO = {
  pronto: { frase: 'CHAME', depois: 'CHAME_COMO' },
  em_analise: { frase: 'MODELO_EM_ANALISE', depois: 'QUANDO_APROVAR' },
  nenhum: { frase: 'SEM_MODELO', depois: 'SEM_MODELO_PORQUE' },
};
const FRASES = {
  pronto: 'PRONTO',
  lendo: 'PRONTO_LENDO',
  esperando: 'RESOLVIDO',
  falhou: 'FALHOU',
  falta: 'FALTA',
};
const PEDEM_PDF = ['SEM_SEGURO', 'SEM_PDF', 'PDF_DE_OUTRO'];
// As perguntas de "É" e "Não é".
const PERGUNTAS = ['CONFERIR', 'PDF_NAO_CONFIRMADO'];
const textos = computed(() =>
  props.naoLeu && PEDEM_PDF.includes(props.motivo) ? 'NAO_LEU' : props.motivo
);
const frase = computed(() => {
  if (pedindo.value) return ts(`${textos.value}.FRASE`);
  if (props.estado === 'lendo' && props.foraDoPrazo) return ts('LENDO_O_PDF');
  if (chamando.value) return ts(DO_MODELO[props.modelo].frase);
  if (esperando.value && !props.porModelo) return ts('PARTE_FEITA');
  if (props.estado === 'falhou' && soQuandoEscrever.value)
    return ts('FALHOU_FORA_DO_PRAZO');
  // Confirmado o PDF que ele pediu, é o arquivo que sai.
  return props.estado === 'pronto' && props.motivo === 'PDF_NAO_CONFIRMADO'
    ? ts('PRONTO_PARA_MANDAR')
    : ts(FRASES[props.estado]);
});
// O que o agente já disse, ou o que acontece depois das 24 horas, dito antes do
// toque e depois dele.
const depois = computed(() => {
  if (props.estado === 'falta')
    return soQuandoEscrever.value && !props.podeResponder
      ? ts('FALTA_QUANDO_ESCREVER')
      : ts('FALTA_PORQUE');
  if (props.estado !== 'lendo' && soQuandoEscrever.value)
    return ts('QUANDO_ESCREVER');
  if (pedindo.value) return props.faltaChamar ? ts('DEPOIS') : '';
  if (!esperando.value) return '';
  if (!chamando.value) return ts('CHAMADO');
  return ts(DO_MODELO[props.modelo].depois);
});
const semModelo = computed(() => chamando.value && props.modelo === 'nenhum');
const comBotao = computed(
  () =>
    pedindo.value ||
    props.estado === 'falhou' ||
    (chamando.value && props.modelo === 'pronto') ||
    (semModelo.value && props.podeCriarModelo)
);
const dono = computed(() => {
  const { segurado, outroNome, outroDocumento } = props;
  if (!pedindo.value) return '';
  if (!segurado) return outroDocumento ? ts('OUTRO_CPF') : '';
  return outroDocumento && !outroNome
    ? ts('NO_NOME_DE_COM_OUTRO_CPF', { segurado })
    : ts('NO_NOME_DE', { segurado });
});
const mostraSeguro = computed(
  () =>
    !['falhou', 'falta', 'esperando'].includes(props.estado) &&
    Boolean(props.seguro)
);
const conferindo = computed(
  () => pedindo.value && PERGUNTAS.includes(props.motivo)
);
const comVer = computed(
  () => conferindo.value && !props.segurado && props.temSeguro
);
const verAntes = computed(() => comVer.value && !props.visto);
const podeVerDeNovo = computed(() => comVer.value && props.visto);
const semDestaque = computed(
  () => conferindo.value && (props.outroNome || props.outroDocumento)
);
const principal = computed(() => {
  if (semModelo.value) return { evento: 'criarModelo', texto: 'CRIAR_MODELO' };
  if (chamando.value) return { evento: 'chamar', texto: 'ESCOLHER_MODELO' };
  if (!pedindo.value) return { evento: 'tentar', texto: 'TENTAR_DE_NOVO' };
  if (verAntes.value) return { evento: 'ver', texto: `${props.motivo}.VER` };
  return { evento: 'resolver', texto: `${textos.value}.BOTAO` };
});
const APARENCIAS = {
  pedindo: ['i-lucide-shield-question', 'bg-n-blue-3 text-n-blue-11'],
  lendo: [
    'i-lucide-loader-circle animate-spin motion-reduce:animate-none',
    'bg-n-blue-3 text-n-blue-11',
  ],
  pronto: ['i-lucide-check', 'bg-n-teal-3 text-n-teal-11'],
  esperando: ['i-lucide-check', 'bg-n-teal-3 text-n-teal-11'],
  chamando: ['i-lucide-message-circle', 'bg-n-blue-3 text-n-blue-11'],
  falhou: ['i-lucide-circle-alert', 'bg-n-ruby-3 text-n-ruby-11'],
  falta: ['i-lucide-message-circle', 'bg-n-blue-3 text-n-blue-11'],
};
const aparencia = computed(
  () => APARENCIAS[chamando.value ? 'chamando' : props.estado]
);

// Um botão nasce onde estava o outro: o segundo toque de quem toca duas vezes
// não vale.
const TOQUE_REPETIDO_MS = 1000;
let trocouEm = 0;
watch(
  () => [props.estado, props.motivo, props.visto],
  async () => {
    trocouEm = Date.now();
    const tinhaFoco = raiz.value?.contains(document.activeElement);
    await nextTick();
    if (tinhaFoco) raiz.value?.focus({ preventScroll: true });
  },
  { flush: 'pre' }
);
const TOQUES = {
  resolver: () => emit('resolver'),
  ver: () => emit('ver'),
  naoE: () => emit('naoE'),
  desfazer: () => emit('desfazer'),
  tentar: () => emit('tentar'),
  chamar: () => emit('chamar'),
  criarModelo: () => emit('criarModelo'),
};
const tocar = evento => {
  if (Date.now() - trocouEm >= TOQUE_REPETIDO_MS) TOQUES[evento]();
};
</script>

<template>
  <section
    ref="raiz"
    role="status"
    tabindex="-1"
    data-seguro-com-a-equipe
    :data-motivo="motivo"
    :data-estado="estado"
    class="flex p-4 my-4 border me-16 ms-4 rounded-xl border-n-weak bg-n-solid-2 text-n-slate-12 focus:outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
    :class="larga ? 'items-center gap-4' : 'flex-col gap-4'"
  >
    <div class="flex items-start flex-1 min-w-0 gap-3">
      <span
        class="grid -my-1 rounded-full size-8 shrink-0 place-items-center"
        :class="aparencia[1]"
        aria-hidden="true"
      >
        <span class="size-4" :class="aparencia[0]" />
      </span>
      <div class="flex flex-col min-w-0 gap-1">
        <p class="m-0 text-base font-semibold leading-6 text-pretty">
          {{ frase }}
        </p>
        <p
          v-if="pergunta"
          data-pergunta
          class="m-0 text-sm font-medium leading-5 break-words text-pretty text-n-slate-12"
        >
          {{ ts('A_PERGUNTA', { pergunta }) }}
        </p>
        <p
          v-if="dono"
          data-segurado
          class="m-0 text-sm font-medium leading-5 text-pretty text-n-slate-12"
        >
          {{ dono }}
        </p>
        <p
          v-if="mostraSeguro"
          data-seguro
          class="m-0 text-sm leading-5 text-pretty text-n-slate-11"
        >
          {{ semPontoSolto(seguro) }}
        </p>
        <p
          v-if="depois"
          data-depois
          class="m-0 text-sm leading-5 text-pretty text-n-slate-11"
        >
          {{ depois }}
        </p>
        <p
          v-if="semModelo && !podeCriarModelo"
          data-a-quem-pedir
          class="m-0 text-sm font-medium leading-5 text-pretty text-n-slate-12"
        >
          {{ ts('PECA_UM_MODELO') }}
        </p>
        <Button
          v-if="podeVerDeNovo"
          type="button"
          variant="link"
          class="self-start -my-2 min-h-11"
          data-ver-de-novo
          :label="ts(`${motivo}.VER`)"
          @click="emit('ver')"
        />
      </div>
    </div>
    <div
      v-if="comBotao"
      class="flex flex-wrap gap-3"
      :class="larga ? 'shrink-0' : 'w-full'"
    >
      <Button
        type="button"
        :variant="semDestaque ? 'outline' : 'solid'"
        :color="semDestaque ? 'slate' : 'blue'"
        class="!min-h-11 !rounded-xl"
        :class="[
          !larga && 'grow',
          ocupado && 'disabled:!opacity-100',
          semDestaque && '!outline-n-slate-7 !text-n-slate-12',
        ]"
        data-resolver
        :aria-busy="ocupado"
        :disabled="ocupado"
        @click="tocar(principal.evento)"
      >
        <!-- O giro entra no lugar do texto: o botão não muda de tamanho. -->
        <span class="grid min-w-0 place-items-center [&>*]:[grid-area:1/1]">
          <span class="max-w-full truncate" :class="ocupado && 'opacity-0'">
            {{ ts(principal.texto) }}
          </span>
          <Spinner v-if="ocupado" class="!size-5" />
        </span>
      </Button>
      <Button
        v-if="conferindo && !verAntes"
        type="button"
        variant="outline"
        color="slate"
        class="!min-h-11 !rounded-xl"
        :class="[
          !larga && 'grow',
          semDestaque && '!outline-n-slate-7 !text-n-slate-12',
        ]"
        data-nao-e
        :label="ts(`${motivo}.NAO`)"
        :disabled="ocupado"
        @click="tocar('naoE')"
      />
      <Button
        v-if="podeDesfazer"
        type="button"
        variant="link"
        icon="i-lucide-undo-2"
        class="min-h-11"
        data-desfazer
        :label="ts('DESFAZER')"
        :disabled="ocupado"
        @click="tocar('desfazer')"
      />
    </div>
    <Button
      v-else-if="podeDesfazer"
      type="button"
      variant="link"
      icon="i-lucide-undo-2"
      class="min-h-11 shrink-0"
      :class="!larga && '-my-3 ms-11 self-start'"
      data-desfazer
      :label="ts('DESFAZER')"
      :is-loading="ocupado"
      :disabled="ocupado"
      @click="tocar('desfazer')"
    />
  </section>
</template>
