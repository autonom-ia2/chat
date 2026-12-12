<script setup>
// #3669 — "Como o chat aparece": tudo salva sozinho, com "Salvo · Desfazer" — a cor e o tempo de resposta na hora; o
// título e a frase quando a pessoa sai do campo. Na frente, só as cores e uma linha com o texto; o texto abre em "Mudar o
// texto" e o tempo de resposta fica recolhido. O chat que já está no site lê tudo do servidor: muda sem colar o código.
import { computed, onBeforeUnmount, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import ColorPicker from 'dashboard/components-next/colorpicker/ColorPicker.vue';
import BotaoMaisOpcoes from './BotaoMaisOpcoes.vue';
import SalvoDesfazer from './SalvoDesfazer.vue';
import { useSalvarNoCanal } from './useSalvarNoCanal';

const props = defineProps({
  inbox: { type: Object, required: true },
  travada: { type: Boolean, default: false },
});

// O que a prévia ao lado mostra, já com o que a pessoa está escrevendo.
const previa = defineModel('previa', { type: Object, default: () => ({}) });

const CORES = ['#1F93FF', '#0E9F6E', '#7C3AED', '#E11D48', '#111827'];
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const nomeDaCor = (t, valor) =>
  t(`CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.CORES.C${valor.slice(1)}`);
const TEMPOS = ['in_a_few_minutes', 'in_a_few_hours', 'in_a_day'];

const { t } = useI18n();
const id = useId();
const idDoCanal = () => props.inbox.id;
const escolha = useSalvarNoCanal(idDoCanal);
let espera = null;
// O que foi escolhido por último (cor ou tempo): o "Salvo · Desfazer" e o erro aparecem perto dele.
const ultimaEscolha = ref('cor');
// O que é raro fica recolhido: o tempo de resposta; e o texto, que a prévia ao lado já mostra.
const maisOpcoes = ref(false);
const mudandoTexto = ref(false);
// Com o tempo sem salvar, o bloco não se recolhe: o erro e o "Tentar de novo" não somem com ele.
const tempoAberto = computed({
  get: () =>
    maisOpcoes.value ||
    (ultimaEscolha.value === 'tempo' && escolha.estado.value === 'erro'),
  set: aberto => {
    maisOpcoes.value = aberto;
  },
});

const textos = useSalvarNoCanal(idDoCanal);

const cor = ref(props.inbox.widget_color || CORES[0]);
const tempo = ref(props.inbox.reply_time || TEMPOS[0]);
const titulo = ref(props.inbox.welcome_title || '');
const frase = ref(props.inbox.welcome_tagline || '');

// O servidor mudou (outra parte salvou, Desfazer): o que não está sendo editado acompanha.
watch(
  () => [props.inbox.widget_color, props.inbox.reply_time],
  ([novaCor, novoTempo]) => {
    // Com erro, a escolha que não salvou fica na tela; com o seletor no meio do movimento, a cor não pula.
    if (escolha.estado.value === 'erro' || espera) return;
    cor.value = novaCor || CORES[0];
    tempo.value = novoTempo || TEMPOS[0];
  }
);
const textosSalvos = ref({ titulo: titulo.value, frase: frase.value });
// Compara como o servidor guarda (sem espaço nas pontas): "Olá " salvo vira "Olá" e não fica pendente para sempre.
const mudouOsTextos = () =>
  titulo.value.trim() !== textosSalvos.value.titulo.trim() ||
  frase.value.trim() !== textosSalvos.value.frase.trim();
watch(
  () => [props.inbox.welcome_title, props.inbox.welcome_tagline],
  ([novoTitulo, novaFrase]) => {
    const editando = mudouOsTextos();
    textosSalvos.value = { titulo: novoTitulo || '', frase: novaFrase || '' };
    if (editando) return;
    titulo.value = textosSalvos.value.titulo;
    frase.value = textosSalvos.value.frase;
  }
);

const textoDoTempo = valor =>
  ({
    in_a_few_minutes: t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.TEMPO.MINUTOS'),
    in_a_few_hours: t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.TEMPO.HORAS'),
    in_a_day: t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.TEMPO.DIA'),
  })[valor];
const opcoesDeTempo = computed(() =>
  TEMPOS.map(valor => ({ value: valor, label: textoDoTempo(valor) }))
);
const tempoNoChat = computed(
  () =>
    ({
      in_a_few_minutes: t(
        'INBOX_MGMT.WIDGET_BUILDER.REPLY_TIME.IN_A_FEW_MINUTES'
      ),
      in_a_few_hours: t('INBOX_MGMT.WIDGET_BUILDER.REPLY_TIME.IN_A_FEW_HOURS'),
      in_a_day: t('INBOX_MGMT.WIDGET_BUILDER.REPLY_TIME.IN_A_DAY'),
    })[tempo.value]
);

watch(
  [cor, tempoNoChat, titulo, frase],
  () => {
    previa.value = {
      cor: cor.value,
      tempo: tempoNoChat.value,
      titulo: titulo.value,
      frase: frase.value,
    };
  },
  { immediate: true }
);

const salvarEscolha = (campos, antes) => {
  ultimaEscolha.value = 'reply_time' in campos ? 'tempo' : 'cor';
  return escolha.salvar({ channel: campos }, { channel: antes });
};
// O Desfazer volta ao que está salvo no canal, não ao rascunho da tela (que pode ser uma escolha que não salvou).
const escolherCor = nova => {
  if (props.travada || nova === cor.value) return;
  // Uma cor pronta escolhida enquanto o seletor espera ganha: o seletor não salva depois por cima dela.
  clearTimeout(espera);
  espera = null;
  cor.value = nova;
  salvarEscolha(
    { widget_color: nova },
    { widget_color: props.inbox.widget_color }
  );
};

// "Outra cor": o seletor muda a cada movimento; salva quando a pessoa para por um instante.
const mexerNaCor = nova => {
  if (props.travada) return;
  cor.value = nova;
  clearTimeout(espera);
  espera = setTimeout(() => {
    espera = null;
    const antes = props.inbox.widget_color;
    if (antes !== nova)
      salvarEscolha({ widget_color: nova }, { widget_color: antes });
  }, 700);
};
onBeforeUnmount(() => clearTimeout(espera));

const escolherTempo = novo => {
  if (props.travada || novo === tempo.value) return;
  tempo.value = novo;
  salvarEscolha({ reply_time: novo }, { reply_time: props.inbox.reply_time });
};

const corPronta = computed(() =>
  CORES.includes((cor.value || '').toUpperCase())
);

// Para o aviso de sair sem salvar (NoSeuSite).
const pendente = computed(() => !props.travada && mudouOsTextos());

// O que foi mandado já conta como salvo: sair do campo e sair da parte não mandam duas vezes, e o Desfazer do envio
// seguinte volta só a ele. Se não salvou, volta a pendente, com o erro e o aviso de sair.
let emCurso = Promise.resolve(true);
const salvarTextos = () => {
  const enviado = { titulo: titulo.value.trim(), frase: frase.value.trim() };
  const antes = textosSalvos.value;
  textosSalvos.value = enviado;
  emCurso = textos
    .salvar(
      {
        channel: {
          welcome_title: enviado.titulo,
          welcome_tagline: enviado.frase,
        },
      },
      {
        channel: {
          welcome_title: antes.titulo,
          welcome_tagline: antes.frase,
        },
      }
    )
    .then(salvou => {
      if (!salvou && textosSalvos.value === enviado) textosSalvos.value = antes;
      return salvou;
    });
  return emCurso;
};
// Sair do campo salva; sem mudança, não chama o servidor.
const aoSairDoCampo = () => {
  if (pendente.value) salvarTextos();
};
defineExpose({
  pendente,
  salvarPendente: salvarTextos,
  esperarSalvar: () => emCurso,
});
</script>

<template>
  <section
    class="flex flex-col gap-5 p-5 shadow-sm sm:p-6 rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
    data-cartao="aparencia"
    :aria-labelledby="`${id}-titulo`"
  >
    <header class="flex flex-col gap-1">
      <h3
        :id="`${id}-titulo`"
        class="m-0 text-lg font-semibold text-n-slate-12"
      >
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.TITULO') }}
      </h3>
      <p class="m-0 text-sm text-n-slate-11">
        {{
          travada
            ? $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.APOIO_SO_VER')
            : $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.APOIO')
        }}
      </p>
    </header>

    <!-- No celular, a prévia fica aqui em cima, perto da cor; no computador, ao lado. -->
    <slot name="previa" />

    <fieldset class="flex flex-col gap-2 p-0 m-0 border-0">
      <legend class="p-0 mb-2 text-sm font-semibold text-n-slate-12">
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.COR') }}
      </legend>
      <div class="flex flex-wrap items-center gap-2" data-cores>
        <button
          v-for="opcao in CORES"
          :key="opcao"
          type="button"
          :aria-pressed="cor.toUpperCase() === opcao"
          :aria-disabled="travada || undefined"
          :aria-label="nomeDaCor($t, opcao)"
          :title="nomeDaCor($t, opcao)"
          class="grid transition rounded-xl size-12 place-items-center focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
          :class="[
            cor.toUpperCase() === opcao
              ? 'ring-2 ring-offset-2 ring-n-blue-9 ring-offset-n-solid-1'
              : 'ring-1 ring-inset ring-n-weak',
            travada
              ? 'cursor-default'
              : 'hover:scale-105 motion-reduce:hover:scale-100',
          ]"
          :data-cor="opcao"
          @click="escolherCor(opcao)"
        >
          <span
            class="rounded-lg size-10 ring-1 ring-inset ring-n-alpha-black2 dark:ring-white/40"
            :style="{ backgroundColor: opcao }"
            aria-hidden="true"
          />
        </button>
        <div
          v-if="!travada"
          class="flex items-center gap-2 ms-1"
          :class="{
            'rounded-xl ring-2 ring-offset-2 ring-n-blue-9 ring-offset-n-solid-1':
              !corPronta,
          }"
          data-outra-cor
        >
          <span class="text-sm text-n-slate-11 ps-2">
            {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.OUTRA_COR') }}
          </span>
          <!-- O código da cor (#1F93FF) fica dentro do seletor: na frente, só a bolinha. -->
          <ColorPicker
            :model-value="cor"
            class="[&_.truncate]:sr-only"
            @update:model-value="mexerNaCor"
          />
        </div>
        <span
          v-else-if="!corPronta"
          class="inline-flex items-center gap-2 px-3 text-sm rounded-xl min-h-12 ring-2 ring-n-blue-9 text-n-slate-12"
        >
          <span
            class="rounded-md size-5"
            :style="{ backgroundColor: cor }"
            aria-hidden="true"
          />
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.OUTRA_COR') }}
        </span>
      </div>
    </fieldset>

    <SalvoDesfazer
      v-if="!travada && escolha.estado.value && ultimaEscolha === 'cor'"
      :estado="escolha.estado.value"
      :falhas="escolha.falhas.value"
      :inbox="inbox"
      :o-que="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.COR')"
      :pode-desfazer="escolha.podeDesfazer()"
      @desfazer="escolha.desfazer"
      @tentar-de-novo="escolha.tentarDeNovo"
    />

    <!-- O texto: na frente, uma linha; para mudar, os dois campos, que salvam ao sair. -->
    <div class="flex flex-col gap-3 pt-4 border-t border-n-weak" data-texto>
      <div class="flex items-center gap-3">
        <p class="flex-1 min-w-0 m-0 text-sm text-n-slate-11">
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.TEXTO_DO_CHAT') }}
          <strong class="font-semibold text-n-slate-12">
            {{
              titulo ||
              $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.TITULO_EXEMPLO')
            }}
          </strong>
        </p>
        <button
          v-if="!travada"
          type="button"
          class="px-1 text-sm font-semibold underline rounded-lg shrink-0 min-h-11 text-n-blue-11 underline-offset-4 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          :aria-expanded="mudandoTexto"
          :aria-controls="`${id}-texto`"
          data-mudar-texto-do-chat
          @click="mudandoTexto = !mudandoTexto"
        >
          {{
            mudandoTexto
              ? $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.PRONTO')
              : $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.MUDAR_TEXTO')
          }}
        </button>
      </div>
      <div
        v-if="mudandoTexto && !travada"
        :id="`${id}-texto`"
        class="flex flex-col gap-4"
      >
        <div class="flex flex-col gap-2">
          <label
            :for="`${id}-titulo-do-chat`"
            class="text-sm font-semibold text-n-slate-12"
          >
            {{
              $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.TITULO_DO_CHAT')
            }}
          </label>
          <input
            :id="`${id}-titulo-do-chat`"
            v-model="titulo"
            type="text"
            maxlength="255"
            :placeholder="
              $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.TITULO_EXEMPLO')
            "
            class="reset-base w-full px-4 mb-0 text-base rounded-xl min-h-12 bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 border-0 focus:ring-2 focus:ring-n-blue-9"
            data-titulo-do-chat
            @blur="aoSairDoCampo"
          />
        </div>
        <div class="flex flex-col gap-2">
          <label
            :for="`${id}-frase`"
            class="text-sm font-semibold text-n-slate-12"
          >
            {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.FRASE') }}
          </label>
          <textarea
            :id="`${id}-frase`"
            v-model="frase"
            rows="3"
            maxlength="255"
            :placeholder="
              $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.FRASE_EXEMPLO')
            "
            class="w-full h-auto px-4 py-3 mb-0 text-base resize-none rounded-xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 border-0 focus:ring-2 focus:ring-n-blue-9"
            data-frase
            @blur="aoSairDoCampo"
          />
        </div>
      </div>
      <SalvoDesfazer
        v-if="
          !travada && textos.estado.value && textos.estado.value !== 'salvando'
        "
        :estado="textos.estado.value"
        :falhas="textos.falhas.value"
        :inbox="inbox"
        :o-que="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.O_TEXTO')"
        :pode-desfazer="textos.podeDesfazer()"
        @desfazer="textos.desfazer"
        @tentar-de-novo="textos.tentarDeNovo"
      />
    </div>

    <!-- O tempo de resposta: raro, recolhido; abre para baixo, como os outros. -->
    <div class="-mt-2">
      <BotaoMaisOpcoes
        v-model="tempoAberto"
        :controla="`${id}-tempo-de-resposta`"
        :rotulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.TEMPO_ROTULO')"
        :resumo="textoDoTempo(tempo)"
      />
      <div
        v-if="tempoAberto"
        :id="`${id}-tempo-de-resposta`"
        class="flex flex-col gap-3 pt-2"
        data-mais-da-aparencia
      >
        <div class="flex flex-col gap-2">
          <label
            :for="`${id}-tempo`"
            class="text-sm font-semibold text-n-slate-12"
          >
            {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.TEMPO') }}
          </label>
          <ChoiceSelect
            :model-value="tempo"
            class="w-full sm:w-72"
            :trigger-id="`${id}-tempo`"
            variante="campo"
            :aria-label="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.TEMPO')"
            :options="opcoesDeTempo"
            :disabled="travada"
            @update:model-value="escolherTempo"
          />
        </div>
        <SalvoDesfazer
          v-if="!travada && escolha.estado.value && ultimaEscolha === 'tempo'"
          :estado="escolha.estado.value"
          :falhas="escolha.falhas.value"
          :inbox="inbox"
          :o-que="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.APARENCIA.TEMPO')"
          :pode-desfazer="escolha.podeDesfazer()"
          @desfazer="escolha.desfazer"
          @tentar-de-novo="escolha.tentarDeNovo"
        />
      </div>
    </div>
  </section>
</template>
