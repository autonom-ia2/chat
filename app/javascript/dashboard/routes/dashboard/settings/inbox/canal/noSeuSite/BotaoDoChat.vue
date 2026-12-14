<script setup>
// #3753 — o botão do chat no site: o canto, o jeito (redondo ou com texto) e o texto. Ficam no canal e salvam como a cor:
// o canto e o jeito na hora, o texto ao sair do campo, com "Salvo · Desfazer". O chat que já está no site lê do servidor,
// sem colar o código de novo. Se o código colado antes trouxer o botão escrito nele, vale o que está lá (decisão A do
// Rodrigo, 14/12). O chat do site avisa o servidor (#3753 A): só a esses sites a tela avisa, de cara, que é preciso mandar
// o código novo uma vez. Sem o aviso do site ainda (nenhuma visita), "Não mudou no site?" explica depois de salvar.
import { computed, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import BotaoMaisOpcoes from './BotaoMaisOpcoes.vue';
import EscolhaEmCartoes from './EscolhaEmCartoes.vue';
import SalvoDesfazer from './SalvoDesfazer.vue';
import { useSalvarNoCanal } from './useSalvarNoCanal';
import {
  botaoDoCanal,
  esquecerBotaoDoNavegador,
  lerBotaoDoNavegador,
  mesmoBotao,
} from './codigoDoSite';

const props = defineProps({
  inbox: { type: Object, required: true },
  travada: { type: Boolean, default: false },
});

const emit = defineEmits(['mandarCodigo']);

// { posicao, jeito, textoDoBotao, botaoNaoSalvo }: o que a prévia ao lado desenha.
const previa = defineModel('previa', { type: Object, default: () => ({}) });

const { t } = useI18n();
const id = useId();
const salvo = computed(() => botaoDoCanal(props.inbox));
const escolha = useSalvarNoCanal(() => props.inbox.id);

// O que o chat do site contou na última visita: true, o código de lá traz o botão escrito e a escolha daqui não muda o
// site; false, o site segue o canal; null, ainda não sabemos.
const botaoNoCodigo = computed(() => props.inbox.site_bubble_in_code ?? null);
// O site trocou o código antigo pelo novo com a tela aberta (ela busca o canal de novo ao voltar à aba): confirma.
const codigoNovoPronto = ref(false);
watch(botaoNoCodigo, (agora, antes) => {
  if (antes === true && agora === false) codigoNovoPronto.value = true;
});

const canto = ref(salvo.value.position);
const jeito = ref(salvo.value.type);
const texto = ref(salvo.value.launcherTitle);
const aberto = ref(false);
const naoMudou = ref(false);
// Com o botão escrito no código do site, o bloco abre: o aviso é o primeiro passo, antes de escolher. Também quando o
// aviso chega depois (a lista de canais atualizou com a tela aberta).
watch(
  botaoNoCodigo,
  valor => {
    if (valor === true) aberto.value = true;
  },
  { immediate: true }
);

const naoSalvou = computed(() => escolha.estado.value === 'erro');
const mudouOTexto = () => texto.value.trim() !== salvo.value.launcherTitle;

const comoGuarda = botao => ({
  bubble_position: botao.position,
  bubble_type: botao.type,
  launcher_title: botao.launcherTitle,
});
// Cada pedido leva o botão inteiro que está na tela: um pedido que falhou no meio não deixa o site diferente da tela
// quando o seguinte salva, e o "Tentar de novo" é só mandar a tela de novo. O "Desfazer" volta ao último botão que o
// servidor confirmou, nunca a um valor que ficou só no caminho.
const daTela = () => ({
  bubble_position: canto.value,
  bubble_type: jeito.value,
  launcher_title: texto.value.trim(),
});
let confirmado = comoGuarda(salvo.value);
let aCaminho = 0;
let ultimoFoiDesfazer = false;
// O último pedido foi o "Usar essa escolha": quando ele salvar (de primeira ou no "Tentar de novo"), o aviso sai.
let pedidoDoNavegador = false;
let textoDaTela = texto.value;
let emCurso = Promise.resolve(true);

// O botão do canal mudou por fora dos pedidos desta parte (o Desfazer): a tela acompanha. Com pedido a caminho, a
// resposta de um pedido anterior não troca a escolha; com erro, a escolha que não salvou fica à vista; o texto que a
// pessoa está escrevendo não é trocado.
const acompanhar = () => {
  if (aCaminho || naoSalvou.value) return;
  confirmado = comoGuarda(salvo.value);
  canto.value = salvo.value.position;
  jeito.value = salvo.value.type;
  if (texto.value.trim() === textoDaTela.trim())
    texto.value = salvo.value.launcherTitle;
  textoDaTela = salvo.value.launcherTitle;
};
watch(
  () => [salvo.value.position, salvo.value.type, salvo.value.launcherTitle],
  acompanhar
);

const salvar = () => {
  const campos = daTela();
  ultimoFoiDesfazer = false;
  pedidoDoNavegador = false;
  aCaminho += 1;
  emCurso = escolha
    .salvar({ channel: campos }, { channel: { ...confirmado } })
    .then(salvou => {
      aCaminho -= 1;
      // Salvou: a tela já mostra o que foi mandado, que agora é o do canal. Não salvou: a escolha fica à vista.
      if (salvou) {
        confirmado = campos;
        textoDaTela = campos.launcher_title;
      }
      return salvou;
    });
  return emCurso;
};

const escolherCanto = novo => {
  if (props.travada || novo === canto.value) return;
  canto.value = novo;
  salvar();
};
const escolherJeito = novo => {
  if (props.travada || novo === jeito.value) return;
  jeito.value = novo;
  salvar();
};
// O texto a caminho: o Enter e o sair do campo logo depois não mandam o mesmo duas vezes.
let enviando = null;
const salvarTexto = () => {
  const novo = texto.value.trim();
  enviando = novo;
  return salvar().finally(() => {
    if (enviando === novo) enviando = null;
  });
};
const aoSairDoTexto = () => {
  if (!props.travada && mudouOTexto() && texto.value.trim() !== enviando)
    salvarTexto();
};

// O "Desfazer" vai direto pelo composable; o "Tentar de novo" depois dele repete o desfazer.
const desfazer = () => {
  ultimoFoiDesfazer = true;
  pedidoDoNavegador = false;
  return escolha.desfazer();
};

// A escolha que a tela de antes deixou neste navegador. Igual à do canal, não há o que decidir: esquece em silêncio.
const doNavegador = ref(lerBotaoDoNavegador(props.inbox.id));
if (doNavegador.value && mesmoBotao(doNavegador.value, salvo.value)) {
  esquecerBotaoDoNavegador(props.inbox.id);
  doNavegador.value = null;
}
const oferecerDoNavegador = computed(
  () => !props.travada && Boolean(doNavegador.value)
);
const esquecerDoNavegador = () => {
  esquecerBotaoDoNavegador(props.inbox.id);
  doNavegador.value = null;
};
const usarDoNavegador = async () => {
  const botao = doNavegador.value;
  canto.value = botao.position;
  jeito.value = botao.type;
  texto.value = botao.launcherTitle;
  const pedido = salvar();
  pedidoDoNavegador = true;
  if (await pedido) esquecerDoNavegador();
};

// "Tentar de novo": manda a tela de novo (o texto que está nela vale: a pessoa pode ter corrigido). Depois de um
// Desfazer que falhou, repete o desfazer.
const tentarDeNovo = async () => {
  if (ultimoFoiDesfazer) return escolha.tentarDeNovo();
  const doNavegadorAntes = pedidoDoNavegador;
  const pedido = salvar();
  // Continua sendo o pedido do navegador: se esta tentativa falhar, a próxima ainda tira o aviso quando salvar.
  pedidoDoNavegador = doNavegadorAntes;
  const salvou = await pedido;
  if (salvou && doNavegadorAntes) esquecerDoNavegador();
  return salvou;
};

const nomeDoCanto = valor =>
  valor === 'left'
    ? t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.ESQUERDA')
    : t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.DIREITA');
// Vazio, o chat do site escreve o texto padrão dele: a tela mostra esse mesmo texto, para a prévia não mentir.
const textoPadrao = () =>
  t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.TEXTO_PADRAO');
const textoNoSite = computed(() => texto.value.trim() || textoPadrao());
// Os desenhos dos cartões na cor do chat, como a prévia: a cor do canal é o único valor que não sai do Tailwind.
const corDoDesenho = computed(() =>
  props.travada
    ? undefined
    : { backgroundColor: props.inbox.widget_color || '#1f93ff' }
);
// "Redondo, no canto direito" ou "Com o texto “Fale conosco”, no canto esquerdo".
const resumoDe = botao => {
  const ondeFica =
    botao.position === 'left'
      ? t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.NO_CANTO_ESQUERDO')
      : t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.NO_CANTO_DIREITO');
  if (botao.type !== 'expanded_bubble')
    return t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.RESUMO_REDONDO', {
      canto: ondeFica,
    });
  return t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.RESUMO_COM_TEXTO', {
    canto: ondeFica,
    texto: botao.launcherTitle || textoPadrao(),
  });
};
const resumo = computed(() =>
  resumoDe({
    position: canto.value,
    type: jeito.value,
    launcherTitle: texto.value.trim(),
  })
);
// Dentro de uma frase: "Seu site pode estar com o botão assim: redondo, no canto direito."
const resumoNaFrase = botao => {
  const frase = resumoDe(botao);
  return frase.charAt(0).toLocaleLowerCase() + frase.slice(1);
};

const opcoesDoCanto = computed(() => [
  { valor: 'left', rotulo: nomeDoCanto('left') },
  { valor: 'right', rotulo: nomeDoCanto('right') },
]);
const opcoesDoJeito = computed(() => [
  {
    valor: 'standard',
    rotulo: t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.REDONDO'),
  },
  {
    valor: 'expanded_bubble',
    rotulo: t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.COM_TEXTO'),
  },
]);

// Com erro ou com a escolha do navegador para decidir, o bloco não se recolhe: o caminho não some com ele.
const fixo = computed(() => naoSalvou.value || oferecerDoNavegador.value);
// Aberto pelo aviso ou pelo erro, continua aberto depois de resolvido: o "Salvo · Desfazer" não some junto.
watch(
  fixo,
  valor => {
    if (valor) aberto.value = true;
  },
  { immediate: true }
);
const abertoNaTela = computed({
  get: () => aberto.value || fixo.value,
  set: valor => {
    aberto.value = valor;
  },
});

watch(
  [canto, jeito, texto, naoSalvou],
  () => {
    previa.value = {
      posicao: canto.value,
      jeito: jeito.value,
      textoDoBotao: textoNoSite.value,
      botaoNaoSalvo: naoSalvou.value,
    };
  },
  { immediate: true }
);

// Para o aviso de sair sem salvar e o "Salvar e sair" (via o cartão da aparência).
const pendente = computed(() => !props.travada && mudouOTexto());
const salvarPendente = () => (mudouOTexto() ? salvarTexto() : emCurso);
defineExpose({ pendente, salvarPendente, esperarSalvar: () => emCurso });
</script>

<template>
  <div class="-mt-2" data-botao-do-chat>
    <BotaoMaisOpcoes
      v-model="abertoNaTela"
      :fixo="fixo"
      :controla="`${id}-botao`"
      :rotulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.TITULO')"
      :resumo="resumo"
    />
    <div
      v-if="abertoNaTela"
      :id="`${id}-botao`"
      class="flex flex-col gap-4 pt-2"
    >
      <!-- O site com o botão escrito no próprio código (#3753 A): a escolha daqui não muda o site até o código novo. -->
      <div
        v-if="botaoNoCodigo === true"
        class="flex flex-col items-start gap-3 p-4 rounded-xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-5"
        data-botao-no-codigo
      >
        <p class="flex items-start gap-2 m-0 text-sm text-n-slate-12">
          <span
            class="i-lucide-refresh-cw size-4 shrink-0 mt-0.5 text-n-amber-11"
            aria-hidden="true"
          />
          <span class="flex flex-col gap-1">
            <strong class="font-semibold">
              {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.NO_CODIGO') }}
            </strong>
            <span class="text-n-slate-11">
              {{
                travada
                  ? $t(
                      'CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.NO_CODIGO_SO_VER'
                    )
                  : $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.NO_CODIGO_APOIO')
              }}
            </span>
          </span>
        </p>
        <BotaoDaJornada
          secundario
          icone="i-ri-whatsapp-line"
          class="w-full sm:w-auto min-[360px]:[&>span:last-child]:whitespace-nowrap"
          data-mandar-codigo-novo
          :rotulo="
            $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.MANDAR_CODIGO_NOVO')
          "
          @click="emit('mandarCodigo')"
        />
      </div>
      <p
        v-else-if="codigoNovoPronto"
        role="status"
        class="flex items-start gap-2 p-4 m-0 text-sm font-semibold rounded-xl bg-n-teal-3 text-n-slate-12"
        data-codigo-novo-pronto
      >
        <span
          class="i-lucide-circle-check size-4 shrink-0 mt-0.5 text-n-teal-11"
          aria-hidden="true"
        />
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.CODIGO_NOVO_PRONTO') }}
      </p>

      <!-- A escolha que a tela de antes guardou neste computador: usar uma vez, ou deixar como está. -->
      <div
        v-if="oferecerDoNavegador"
        class="flex flex-col items-start gap-3 p-4 rounded-xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-5"
        data-botao-do-navegador
      >
        <p class="flex items-start gap-2 m-0 text-sm text-n-slate-12">
          <span
            class="i-lucide-monitor size-4 shrink-0 mt-0.5 text-n-amber-11"
            aria-hidden="true"
          />
          <span class="flex flex-col gap-1">
            <strong class="font-semibold">
              {{
                $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.NO_NAVEGADOR', {
                  escolha: resumoNaFrase(doNavegador),
                })
              }}
            </strong>
            <span class="text-n-slate-11">
              {{
                $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.NO_NAVEGADOR_APOIO')
              }}
            </span>
          </span>
        </p>
        <div class="flex flex-wrap items-center gap-3">
          <BotaoDaJornada
            :rotulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.USAR_ESTA')"
            :carregando="escolha.estado.value === 'salvando'"
            data-usar-do-navegador
            @click="usarDoNavegador"
          />
          <button
            type="button"
            class="px-2 text-base font-semibold underline rounded-lg min-h-12 text-n-blue-11 underline-offset-4 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            data-deixar-como-esta
            @click="esquecerDoNavegador"
          >
            {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.DEIXAR') }}
          </button>
        </div>
      </div>

      <EscolhaEmCartoes
        :model-value="canto"
        :legenda="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.ONDE')"
        :opcoes="opcoesDoCanto"
        :travada="travada"
        data-onde
        @update:model-value="escolherCanto"
      >
        <template #desenho="{ opcao }">
          <span
            class="relative block w-14 h-10 rounded-md bg-n-alpha-2 ring-1 ring-inset ring-n-slate-6"
            :data-desenho="opcao.valor"
          >
            <span
              class="absolute h-1 rounded-full top-1.5 left-1.5 right-4 bg-n-slate-6"
            />
            <span
              class="absolute rounded-full bottom-1.5 size-3"
              :class="[
                opcao.valor === 'left' ? 'left-1.5' : 'right-1.5',
                travada && 'bg-n-slate-9',
              ]"
              :style="corDoDesenho"
            />
          </span>
        </template>
      </EscolhaEmCartoes>
      <EscolhaEmCartoes
        :model-value="jeito"
        :legenda="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.JEITO')"
        :opcoes="opcoesDoJeito"
        :travada="travada"
        desenho-largo
        data-jeito
        @update:model-value="escolherJeito"
      >
        <template #desenho="{ opcao }">
          <span
            v-if="opcao.valor === 'standard'"
            class="grid text-white rounded-full size-8 place-items-center"
            :class="travada && 'bg-n-slate-9'"
            :style="corDoDesenho"
          >
            <span class="i-lucide-message-circle size-4" />
          </span>
          <span
            v-else
            class="inline-flex items-center max-w-full gap-1 px-3 py-1.5 text-xs font-semibold text-white rounded-2xl min-h-8"
            :class="travada && 'bg-n-slate-9'"
            :style="corDoDesenho"
          >
            <span class="i-lucide-message-circle size-3.5 shrink-0" />
            <span class="min-w-0 break-words">{{ textoNoSite }}</span>
          </span>
        </template>
      </EscolhaEmCartoes>
      <div v-if="jeito === 'expanded_bubble'" class="flex flex-col gap-2">
        <label
          :for="`${id}-texto-do-botao`"
          class="text-sm font-semibold text-n-slate-12"
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.TEXTO') }}
        </label>
        <input
          :id="`${id}-texto-do-botao`"
          v-model="texto"
          type="text"
          maxlength="40"
          :readonly="travada"
          :placeholder="
            $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.TEXTO_PADRAO')
          "
          class="reset-base w-full px-4 mb-0 text-base rounded-xl min-h-12 bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 border-0 focus:ring-2 focus:ring-n-blue-9 read-only:bg-n-alpha-1"
          data-texto-do-botao
          @blur="aoSairDoTexto"
          @keydown.enter="aoSairDoTexto"
        />
      </div>

      <SalvoDesfazer
        v-if="
          !travada &&
          escolha.estado.value &&
          escolha.estado.value !== 'salvando'
        "
        :estado="escolha.estado.value"
        :falhas="escolha.falhas.value"
        :inbox="inbox"
        :o-que="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.O_BOTAO')"
        :texto-salvo="
          botaoNoCodigo === true
            ? $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.SALVO_SO_AQUI')
            : $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.SALVO')
        "
        :pode-desfazer="escolha.podeDesfazer()"
        @desfazer="desfazer"
        @tentar-de-novo="tentarDeNovo"
      />

      <!-- Sem o aviso do site ainda: o código de lá pode ser o antigo. Aparece depois de salvar (é quando a pessoa vai
           olhar o site) e para quem só vê; antes disso, só plantaria a dúvida. Com o aviso do site, quem fala é ele. -->
      <div
        v-if="
          botaoNoCodigo === null &&
          (travada || ['salvo', 'desfeito'].includes(escolha.estado.value))
        "
        class="flex flex-col items-start gap-2"
        :class="!travada && '-mt-4'"
        data-nao-mudou
      >
        <button
          type="button"
          class="px-1 -mx-1 text-sm font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          :aria-expanded="naoMudou"
          :aria-controls="`${id}-nao-mudou`"
          data-nao-mudou-no-site
          @click="naoMudou = !naoMudou"
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.NAO_MUDOU') }}
        </button>
        <div
          v-if="naoMudou"
          :id="`${id}-nao-mudou`"
          class="flex flex-col items-start gap-3 p-4 rounded-xl bg-n-alpha-1"
        >
          <p class="m-0 text-sm text-n-slate-12">
            {{
              travada
                ? $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.NAO_MUDOU_SO_VER')
                : $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.NAO_MUDOU_APOIO')
            }}
          </p>
          <BotaoDaJornada
            secundario
            icone="i-ri-whatsapp-line"
            data-mandar-de-novo
            :rotulo="
              $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.MANDAR_DE_NOVO')
            "
            @click="emit('mandarCodigo')"
          />
        </div>
      </div>
    </div>
  </div>
</template>
