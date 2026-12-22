<script setup>
// #4012 — mudar as perguntas prontas: sempre quatro campos, e o que ficar em branco não vai. A IA pode escrever outras; as de
// antes voltam com um toque. Salvar já mostra no Instagram.
import { computed, nextTick, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import AvisoDaJornada from '../../canais/conectar/AvisoDaJornada.vue';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import LinkComIcone from './LinkComIcone.vue';
import {
  LIMITE_DA_PERGUNTA,
  comprida,
  emQuatroCampos,
  preenchidas,
} from './telaDasPerguntas';

const props = defineProps({
  iniciais: { type: Array, required: true },
  // O outro conjunto guardado, para voltar a ele.
  deAntes: { type: Array, default: () => [] },
  rotuloDeAntes: { type: String, required: true },
  // As que já estiveram no Instagram passam mesmo maiores que o limite.
  aceitas: { type: Array, default: () => [] },
  // O nome do agente que escreve; vazio quando a conta não tem um.
  agente: { type: String, default: '' },
  podeEscrever: { type: Boolean, default: false },
  // Depois de uma recusa: `iniciais` são as versões curtas, e o foco vai ao aviso, não ao campo.
  curtas: { type: Boolean, default: false },
  // (perguntas da tela) => outras, ou [] quando não deu.
  escreverOutras: { type: Function, required: true },
  // (perguntas) => se salvou.
  salvar: { type: Function, required: true },
});
const emit = defineEmits(['cancelar', 'mudou', 'escrevendo', 'escreveu']);

const { t } = useI18n();
const M = 'INSTAGRAM_PORTAS.PERGUNTAS.MUDANDO';

const campos = ref(emQuatroCampos(props.iniciais));
// Os outros conjuntos, para voltar: { perguntas, rotulo }. Cada toque traz o último e guarda o que estava na tela no começo da
// fila, então nada do que a pessoa digitou se perde e, com dois conjuntos, o mesmo toque desfaz.
const guardados = ref(
  props.deAntes.length
    ? [{ perguntas: props.deAntes, rotulo: props.rotuloDeAntes }]
    : []
);
// O rótulo do que está na tela, para quando ele for guardado: só são "as que eu escrevi" depois que a pessoa digita. Vazio
// quando fomos nós que escrevemos e não há o que guardar.
const rotuloDaTela = ref(props.curtas ? '' : t(`${M}.AS_DE_ANTES`));
const escreveu = ref(false);
const escrevendo = ref(false);
const naoEscreveu = ref(false);
const salvando = ref(false);
const naoSalvou = ref(false);
const faltaPergunta = ref(false);
const lista = ref(null);

const perguntas = computed(() => preenchidas(campos.value));
const erros = computed(() =>
  campos.value.map(campo => comprida(campo, props.aceitas))
);
const pendente = computed(
  () => JSON.stringify(perguntas.value) !== JSON.stringify(props.iniciais)
);
const outroConjunto = computed(() =>
  guardados.value.findLast(
    ({ perguntas: outras }) =>
      JSON.stringify(outras) !== JSON.stringify(perguntas.value)
  )
);
// O exemplo vai no primeiro campo em branco.
const primeiroVazio = computed(() =>
  campos.value.findIndex(campo => !campo.trim())
);

const erroDoCampo = indice => {
  if (erros.value[indice]) return `pergunta-comprida-${indice}`;
  return indice === 0 && faltaPergunta.value ? 'falta-pergunta' : undefined;
};
const focar = indice =>
  nextTick(() => lista.value?.querySelectorAll('textarea')[indice]?.focus());
// Sem abrir o teclado do celular por cima dos botões: lá, quem escolhe o campo é a pessoa.
const focarNoComputador = () => {
  if (window.matchMedia?.('(pointer: fine)').matches) focar(0);
};
const trocar = novas => {
  campos.value = emQuatroCampos(novas);
  naoSalvou.value = false;
  faltaPergunta.value = false;
  emit('mudou', perguntas.value);
};
const digitar = (indice, texto) => {
  campos.value[indice] = texto;
  rotuloDaTela.value = t(`${M}.AS_QUE_ESCREVI`);
  if (perguntas.value.length) faltaPergunta.value = false;
  emit('mudou', perguntas.value);
};

// Cada pedido tem o seu número: cancelar enquanto a IA escreve descarta a resposta que chegar depois.
let pedido = 0;
const pararDeEscrever = () => {
  pedido += 1;
  escrevendo.value = false;
  emit('escrevendo', false);
};
const escrever = async () => {
  pedido += 1;
  const este = pedido;
  naoEscreveu.value = false;
  escrevendo.value = true;
  emit('escrevendo', true);
  // Apagou todas antes de pedir: valem as que estavam na tela.
  const naTela = perguntas.value.length ? perguntas.value : props.iniciais;
  const outras = await props.escreverOutras(naTela);
  if (este !== pedido) return;
  pararDeEscrever();
  if (!outras.length) {
    if (!perguntas.value.length) {
      trocar(naTela);
      rotuloDaTela.value = t(`${M}.AS_DE_ANTES`);
    }
    naoEscreveu.value = true;
    return;
  }
  guardados.value.push({ perguntas: naTela, rotulo: t(`${M}.AS_DE_ANTES`) });
  rotuloDaTela.value = '';
  escreveu.value = true;
  emit('escreveu', true);
  trocar(outras);
  focarNoComputador();
};
// Só preenche os campos: nada vai ao Instagram antes de Salvar.
const voltar = () => {
  const vem = outroConjunto.value;
  const sai = { perguntas: perguntas.value, rotulo: rotuloDaTela.value };
  const ficam = guardados.value.filter(conjunto => conjunto !== vem);
  guardados.value =
    sai.rotulo && sai.perguntas.length ? [sai, ...ficam] : ficam;
  trocar(vem.perguntas);
  rotuloDaTela.value = vem.rotulo;
  escreveu.value = false;
  emit('escreveu', false);
  focarNoComputador();
};
const cancelar = () =>
  escrevendo.value ? pararDeEscrever() : emit('cancelar');

const salvarPendente = async () => {
  const comErro = erros.value.indexOf(true);
  if (comErro >= 0 || !perguntas.value.length) {
    faltaPergunta.value = comErro < 0;
    focar(Math.max(comErro, 0));
    return false;
  }
  salvando.value = true;
  const salvou = await props.salvar(perguntas.value);
  salvando.value = false;
  naoSalvou.value = !salvou;
  return salvou;
};

onMounted(() => {
  if (!props.curtas) focarNoComputador();
});
defineExpose({ pendente, salvarPendente });
</script>

<template>
  <div class="flex flex-col gap-5" data-mudar-perguntas>
    <template v-if="escrevendo">
      <div class="flex flex-col gap-2" aria-hidden="true">
        <div
          v-for="largura in ['w-2/3', 'w-1/2', 'w-3/5', 'w-2/5']"
          :key="largura"
          class="flex items-center h-12 px-3.5 rounded-xl ring-1 ring-inset ring-n-weak"
        >
          <span class="h-4 rounded-lg bg-n-slate-3" :class="largura" />
        </div>
      </div>
      <p
        class="flex items-center gap-2 m-0 text-sm font-medium text-n-slate-12"
        role="status"
        data-escrevendo
      >
        <span
          class="i-lucide-loader-circle size-4 animate-spin motion-reduce:animate-none"
          aria-hidden="true"
        />
        {{
          agente
            ? $t('INSTAGRAM_PORTAS.PERGUNTAS.MUDANDO.ESCREVENDO', { agente })
            : $t('INSTAGRAM_PORTAS.PERGUNTAS.MUDANDO.ESCREVENDO_EQUIPE')
        }}
      </p>
    </template>
    <div v-else ref="lista" class="flex flex-col gap-2">
      <div v-for="(campo, indice) in campos" :key="indice">
        <!-- h-auto: o CSS base do painel fixa o textarea em 4rem, e com altura fixa o field-sizing não age. -->
        <textarea
          rows="1"
          :value="campo"
          :readonly="salvando"
          :aria-label="
            $t('INSTAGRAM_PORTAS.PERGUNTAS.MUDANDO.CAMPO', { n: indice + 1 })
          "
          :placeholder="
            indice === primeiroVazio
              ? $t('INSTAGRAM_PORTAS.PERGUNTAS.MUDANDO.EXEMPLO')
              : ''
          "
          :aria-invalid="erroDoCampo(indice) ? true : undefined"
          :aria-describedby="erroDoCampo(indice)"
          :data-campo="indice"
          class="block w-full h-auto min-h-12 px-3.5 py-3 m-0 text-base leading-6 border-0 resize-none rounded-xl bg-n-solid-1 text-n-slate-12 placeholder:text-n-slate-11 dark:placeholder:text-n-slate-11 ring-inset [field-sizing:content] focus:outline-none dark:focus:outline-none focus-visible:ring-2"
          :class="
            erroDoCampo(indice)
              ? 'ring-2 ring-n-ruby-11 focus-visible:!outline focus-visible:!outline-2 focus-visible:!outline-offset-2 focus-visible:!outline-n-blue-11'
              : 'ring-1 ring-n-slate-7 focus-visible:ring-n-blue-11'
          "
          @input="digitar(indice, $event.target.value)"
          @keydown.enter.prevent="focar(indice + 1)"
        />
        <p
          v-if="erros[indice]"
          :id="`pergunta-comprida-${indice}`"
          class="flex items-start gap-1.5 mt-1.5 mb-0 text-sm text-n-ruby-11"
          data-comprida
        >
          <span
            class="i-lucide-circle-alert size-4 mt-0.5 shrink-0"
            aria-hidden="true"
          />
          {{ $t('INSTAGRAM_PORTAS.PERGUNTAS.MUDANDO.COMPRIDA') }}
          <!-- eslint-disable-next-line @intlify/vue-i18n/no-raw-text -->
          <span class="ms-auto tabular-nums">
            {{ `${[...campo.trim()].length}/${LIMITE_DA_PERGUNTA}` }}
          </span>
        </p>
        <p
          v-if="indice === 0 && faltaPergunta"
          id="falta-pergunta"
          class="flex items-start gap-1.5 mt-1.5 mb-0 text-sm text-n-ruby-11"
          role="alert"
          data-sem-pergunta
        >
          <span
            class="i-lucide-circle-alert size-4 mt-0.5 shrink-0"
            aria-hidden="true"
          />
          {{ $t('INSTAGRAM_PORTAS.PERGUNTAS.MUDANDO.VAZIAS') }}
        </p>
      </div>
    </div>

    <template v-if="!escrevendo">
      <AvisoDaJornada
        v-if="naoEscreveu"
        alerta
        data-nao-escreveu
        :titulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.MUDANDO.NAO_ESCREVEU')"
        :texto="$t('INSTAGRAM_PORTAS.PERGUNTAS.MUDANDO.NAO_ESCREVEU_APOIO')"
      >
        <template #acoes>
          <LinkComIcone
            icone="i-lucide-refresh-cw"
            :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.TENTAR')"
            data-escrever-de-novo
            @click="escrever"
          />
        </template>
      </AvisoDaJornada>
      <div
        v-if="outroConjunto || (podeEscrever && !escreveu && !naoEscreveu)"
        class="flex flex-wrap gap-x-6"
      >
        <LinkComIcone
          v-if="podeEscrever && !escreveu && !naoEscreveu"
          icone="i-lucide-sparkles"
          :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.MUDANDO.ESCREVER')"
          data-escrever-outras
          @click="escrever"
        />
        <LinkComIcone
          v-if="outroConjunto"
          icone="i-lucide-undo-2"
          :rotulo="outroConjunto.rotulo"
          data-voltar-para-antes
          @click="voltar"
        />
      </div>
      <AvisoDaJornada
        v-if="naoSalvou"
        tom="rubi"
        icone="i-lucide-circle-alert"
        alerta
        data-nao-salvou
        :titulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.NAO_SALVOU.TITULO')"
        :texto="$t('INSTAGRAM_PORTAS.PERGUNTAS.NAO_SALVOU.TEXTO')"
      />
    </template>
    <div class="flex flex-col gap-3 sm:flex-row sm:flex-wrap">
      <BotaoDaJornada
        v-if="!escrevendo"
        :rotulo="
          naoSalvou
            ? $t('INSTAGRAM_PORTAS.PERGUNTAS.TENTAR')
            : $t('INSTAGRAM_PORTAS.PERGUNTAS.MUDANDO.SALVAR')
        "
        :icone="naoSalvou ? 'i-lucide-refresh-cw' : ''"
        :carregando="salvando"
        :disabled="salvando"
        data-salvar
        @click="salvarPendente"
      />
      <BotaoDaJornada
        secundario
        :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.MUDANDO.CANCELAR')"
        :disabled="salvando"
        data-cancelar
        @click="cancelar"
      />
    </div>
  </div>
</template>
