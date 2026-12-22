<script setup>
// #4012 — o cartão "Perguntas prontas no Direct". Uma tela por situação (telaDasPerguntas.js): sempre diz se elas estão no
// Instagram, o que houve e o próximo passo. Nada vai ao Instagram sem um toque aqui. Quem só pode ver lê, sem os botões.
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useStore } from 'dashboard/composables/store';
import AvisoDaJornada from '../../canais/conectar/AvisoDaJornada.vue';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import PedirAjudaAEquipe from '../../canais/conectar/PedirAjudaAEquipe.vue';
import AsQueContinuamLa from './AsQueContinuamLa.vue';
import ConfirmarTirar from './ConfirmarTirar.vue';
import EscolherConjunto from './EscolherConjunto.vue';
import LinkComIcone from './LinkComIcone.vue';
import ListaDePerguntas from './ListaDePerguntas.vue';
import MudarPerguntas from './MudarPerguntas.vue';
import {
  FALHA_DE_TIRAR,
  TELAS,
  estaNoInstagram,
  perguntasDaTela,
  telaDasPerguntas,
} from './telaDasPerguntas';
import { usePerguntasProntas } from './usePerguntasProntas';

const props = defineProps({
  inbox: { type: Object, required: true },
  podeMudar: { type: Boolean, default: false },
  quemMuda: { type: String, required: true },
});
// O que o celular ao lado desenha: { perguntas, agente, vai, espera }, ou null quando não há o que mostrar.
const previa = defineModel('previa', { type: Object, default: null });
// O que isto muda no cartão do link: { recado, daVez } (LinkDoDireto.vue).
const paraOLink = defineModel('paraOLink', { type: Object, default: null });

const { t } = useI18n();
const route = useRoute();
const store = useStore();
const T = 'INSTAGRAM_PORTAS.PERGUNTAS';

const caiu = computed(() => Boolean(props.inbox.reauthorization_required));
const {
  dados,
  leitura,
  falhasDaLeitura,
  relendo,
  conferir,
  publicar,
  ficar,
  tirar,
  escreverOutras,
} = usePerguntasProntas({
  caixaId: () => props.inbox.id,
  podeMudar: () => props.podeMudar,
  caiu: () => caiu.value,
});
// Entraram de novo (ou o login caiu agora): lê outra vez.
watch(caiu, conferir);
// O servidor descobriu que o login caiu: a lista de canais traz o aviso do topo, com o botão de entrar.
watch(leitura, valor => {
  if (valor === 'entrar' && !caiu.value) store.dispatch('inboxes/get');
});

// '' | 'mudar' | 'comparar': o que a pessoa abriu por cima da situação.
const modo = ref('');
// Cancelou as versões mais curtas: volta às dela, com o botão de mostrar.
const deixouAsCurtas = ref(false);
// 'publicar' | 'la' | 'daqui' | 'tirar': o botão que espera a resposta.
const esperando = ref('');
// { chave, repetir }: o que não deu, com o botão que tenta de novo.
const falha = ref(null);
const semSaber = computed(() => falha.value?.chave === 'TIRANDO.SEM_SABER');
const naoTirou = computed(() =>
  Boolean(falha.value?.chave.startsWith('TIRANDO'))
);
const acabouDeEntrar = ref(false);
const acabouDeSair = ref(false);
const campos = ref([]);
const iaEscrevendo = ref(false);
const iaEscreveu = ref(false);

const tela = computed(() => {
  const atual = telaDasPerguntas({
    dados: dados.value,
    leitura: leitura.value,
    caiu: caiu.value,
  });
  // Com a edição aberta, a recusa que chega espera a pessoa salvar ou cancelar: o que ela digitou não some.
  const deixaPraDepois =
    deixouAsCurtas.value || modo.value === 'mudar' || !props.podeMudar;
  if (atual === TELAS.RECUSOU && deixaPraDepois) return TELAS.SUGESTAO;
  return atual;
});
const mudando = computed(
  () =>
    props.podeMudar && (modo.value === 'mudar' || tela.value === TELAS.RECUSOU)
);
const comparando = computed(
  () => modo.value === 'comparar' && tela.value === TELAS.JA_TEM
);
const perguntas = computed(() => perguntasDaTela(tela.value, dados.value));
const noInstagram = computed(() => estaNoInstagram(tela.value, dados.value));

watch(
  () => dados.value?.estado,
  (agora, antes) => {
    acabouDeEntrar.value =
      agora === 'publicada' && ['publicando', 'falhou'].includes(antes);
    acabouDeSair.value = agora === 'retirada' && antes === 'publicada';
    deixouAsCurtas.value = false;
    // Acabou de recusar: as de antes podem continuar no Instagram, e só a leitura diz.
    if (antes && agora === 'recusada') conferir();
  }
);

const agente = computed(() => dados.value?.agente?.nome || '');
const quemEscreve = computed(() =>
  dados.value?.agente?.escreve ? agente.value : ''
);
const quemResponde = computed(() =>
  agente.value
    ? t(`${T}.QUEM_RESPONDE`, { agente: agente.value })
    : t(`${T}.EQUIPE_RESPONDE`)
);
const doAgente = computed(() => dados.value?.origem === 'agente');
const tituloDaqui = computed(() => {
  if (dados.value?.origem === 'dono') return t(`${T}.MUDOU_FORA.DAQUI`);
  return doAgente.value
    ? t(`${T}.COMPARAR.DELA`, { agente: agente.value })
    : t(`${T}.COMPARAR.DELA_EQUIPE`);
});
const verDaqui = computed(() => {
  if (dados.value?.origem === 'dono') return t(`${T}.MUDOU_FORA.DAQUI`);
  return doAgente.value
    ? t(`${T}.JA_TEM.VER`, { agente: agente.value })
    : t(`${T}.JA_TEM.VER_EQUIPE`);
});
const usarDaqui = computed(() => {
  if (dados.value?.origem === 'dono') return t(`${T}.MUDOU_FORA.VOLTAR`);
  return doAgente.value
    ? t(`${T}.COMPARAR.USAR`, { agente: agente.value })
    : t(`${T}.COMPARAR.USAR_EQUIPE`);
});

// A recusa não mexe nas que já estavam no Instagram: quem não quer mais nenhuma lá também tem saída.
const recusada = computed(
  () =>
    props.podeMudar &&
    dados.value?.estado === 'recusada' &&
    tela.value !== TELAS.CAIU
);
const etiqueta = computed(() => {
  if (mudando.value || comparando.value || !dados.value || semSaber.value)
    return '';
  // Com as de antes lá, ou sem sabermos, "Ainda não está" desmentiria o bloco delas.
  if (recusada.value && dados.value.no_instagram?.length !== 0) return '';
  if (noInstagram.value) return 'NO_AR';
  const semEtiqueta = [TELAS.LENDO, TELAS.NAO_LEU];
  if (semEtiqueta.includes(tela.value)) return '';
  return dados.value.estado === 'retirada' ? 'SAIU' : 'FORA';
});

const titulo = computed(() =>
  comparando.value ? t(`${T}.COMPARAR.TITULO`) : t(`${T}.TITULO`)
);
const apoio = computed(() => {
  if (comparando.value) return t(`${T}.COMPARAR.APOIO`);
  if (tela.value === TELAS.RECUSOU) return '';
  if (mudando.value) {
    if (!iaEscreveu.value) return t(`${T}.MUDANDO.LIMITE`);
    return quemEscreve.value
      ? t(`${T}.MUDANDO.ESCREVEU`, { agente: quemEscreve.value })
      : t(`${T}.MUDANDO.ESCREVEU_EQUIPE`);
  }
  if ([TELAS.LENDO, TELAS.NAO_LEU].includes(tela.value) || !dados.value)
    return t(`${T}.APOIO_SEM`);
  const soOTitulo = [TELAS.MUDOU_FORA, TELAS.RETIRADA, TELAS.RECUSOU_DE_NOVO];
  if (soOTitulo.includes(tela.value)) return '';
  if (!props.podeMudar && !noInstagram.value) return '';
  // Sem a confirmação do Instagram, não dizemos que elas estão lá.
  // As recusadas também não estão: quem fala delas é o aviso.
  return semSaber.value || recusada.value ? '' : t(`${T}.APOIO`);
});

// As duas telas de falha que mostram as perguntas do dono deixam mudar sem perder nada.
const mostraLista = computed(
  () =>
    dados.value &&
    !comparando.value &&
    ![TELAS.LENDO, TELAS.NAO_LEU].includes(tela.value) &&
    !(tela.value === TELAS.MUDOU_FORA && props.podeMudar)
);
const mostraIntroducao = computed(
  () =>
    tela.value === TELAS.SUGESTAO &&
    dados.value.origem !== 'dono' &&
    props.podeMudar
);
const introducao = computed(() =>
  doAgente.value
    ? t(`${T}.DA_AGENTE`, { agente: agente.value })
    : t(`${T}.NOSSAS`)
);
const partes = computed(() => ({
  name: 'settings_inbox_show',
  params: {
    accountId: route.params.accountId,
    inboxId: props.inbox.id,
    tab: 'quem-atende',
  },
}));
const aceitas = computed(() => [
  ...(dados.value?.daqui || []),
  ...(dados.value?.de_antes || []),
  ...(dados.value?.no_instagram || []),
]);

// `acao` devolve '' quando deu, ou a chave da falha.
const agir = async (chave, acao) => {
  falha.value = null;
  // O aviso fica enquanto tenta de novo, com o botão girando: só sai quando dá certo.
  const tentar = async () => {
    esperando.value = chave;
    const naoDeu = await acao();
    esperando.value = '';
    if (!naoDeu) modo.value = '';
    falha.value = naoDeu ? { chave: naoDeu, repetir: tentar } : null;
  };
  return tentar();
};
const mostrar = (chave = 'publicar') => {
  const lista = dados.value.daqui;
  return agir(chave, async () => ((await publicar(lista)) ? '' : 'NAO_SALVOU'));
};
const ficarComEstas = () =>
  agir('la', async () => ((await ficar()) ? '' : 'NAO_SALVOU'));
const usarConjunto = chave =>
  chave === 'la' ? ficarComEstas() : mostrar('daqui');

const confirmarTirar = ref(null);
// Trocaram em outra aba enquanto a pessoa confirmava: a janela continua, com as novas.
const trocadas = ref([]);
const abrirTirar = () => {
  trocadas.value = [];
  confirmarTirar.value?.open();
};
const tirarDoInstagram = () =>
  agir('tirar', async () => {
    const resultado = await tirar(perguntas.value);
    if (resultado === 'mudaram' && tela.value === TELAS.NO_AR) {
      trocadas.value = perguntas.value;
      confirmarTirar.value?.open();
    } else confirmarTirar.value?.close();
    return FALHA_DE_TIRAR[resultado];
  });

const verAsDeLa = async () => {
  await conferir();
  return leitura.value === 'ok' ? dados.value.no_instagram : null;
};

const abrirMudanca = () => {
  // Cancelar não faz a dúvida sumir: ela só sai quando se sabe.
  if (!semSaber.value) falha.value = null;
  iaEscreveu.value = false;
  campos.value = perguntas.value;
  modo.value = 'mudar';
};
const fecharMudanca = () => {
  if (tela.value === TELAS.RECUSOU) deixouAsCurtas.value = true;
  iaEscreveu.value = false;
  modo.value = '';
};
const salvarMudanca = async lista => {
  const deu = await publicar(lista);
  if (deu) {
    falha.value = null;
    fecharMudanca();
  }
  return deu;
};
watch(
  tela,
  atual => {
    if (atual === TELAS.RECUSOU) campos.value = perguntas.value;
    // Outra situação por baixo (trocaram por fora, entrou no Instagram): a comparação já não vale.
    if (atual !== TELAS.JA_TEM && modo.value === 'comparar') modo.value = '';
  },
  { immediate: true }
);

watch(
  [
    tela,
    perguntas,
    mudando,
    campos,
    iaEscrevendo,
    noInstagram,
    agente,
    semSaber,
  ],
  () => {
    const naoSeSabe =
      tela.value === TELAS.NAO_LEU || (semSaber.value && !mudando.value);
    if (naoSeSabe || (caiu.value && !dados.value)) {
      previa.value = null;
      return;
    }
    previa.value = {
      perguntas: mudando.value ? campos.value : perguntas.value,
      agente: agente.value,
      vai: mudando.value || (!noInstagram.value && tela.value !== TELAS.LENDO),
      espera:
        tela.value === TELAS.LENDO || (mudando.value && iaEscrevendo.value),
    };
  },
  { immediate: true }
);

// Sem as perguntas no Instagram, quem é novo não é reconhecido pelo link. Enquanto há algo a resolver aqui, ele não disputa.
watch(
  [tela, mudando, noInstagram, falha, dados],
  () => {
    let recado = '';
    // Recusadas: as de antes podem continuar lá, e aí quem é novo recebe.
    const deAntes = recusada.value ? dados.value.no_instagram?.length : 0;
    if (noInstagram.value || tela.value === TELAS.RETIRADA) recado = 'numero';
    else if (tela.value === TELAS.SUGESTAO && props.podeMudar && deAntes === 0)
      recado = 'falta';
    const daVez =
      !caiu.value &&
      !falha.value &&
      (!props.podeMudar || (tela.value === TELAS.NO_AR && !mudando.value));
    paraOLink.value = { recado, daVez };
  },
  { immediate: true }
);

// O botão tocado sumiu com a troca de tela: o foco do teclado segue para o aviso, para "Mudar as perguntas"
// ou, na comparação, para a pergunta que ela faz.
const raiz = ref(null);
watch([tela, modo, falha], async (_, [antes]) => {
  if (antes === TELAS.LENDO) return;
  await nextTick();
  if (document.activeElement && document.activeElement !== document.body)
    return;
  const achar = seletor => raiz.value?.querySelector(seletor);
  const alvo = comparando.value
    ? achar('[data-titulo]')
    : achar('[data-aviso-titulo]') || achar('[data-mudar]');
  alvo?.focus({ preventScroll: true });
});

const editor = ref(null);
defineExpose({
  pendente: computed(() => Boolean(mudando.value && editor.value?.pendente)),
  salvarPendente: () => editor.value?.salvarPendente(),
});
</script>

<template>
  <section
    ref="raiz"
    class="flex flex-col gap-5 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 sm:p-6"
    data-perguntas-prontas
    :data-tela="tela"
  >
    <header class="flex flex-col gap-1">
      <div
        class="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between sm:gap-4"
      >
        <h3
          class="m-0 text-lg font-semibold outline-none text-n-slate-12 text-balance"
          tabindex="-1"
          data-titulo
        >
          {{ titulo }}
        </h3>
        <span
          v-if="etiqueta"
          class="inline-flex items-center self-start gap-2 px-3 text-sm font-medium rounded-full min-h-8 whitespace-nowrap shrink-0"
          :class="
            etiqueta === 'NO_AR'
              ? 'bg-n-teal-3 text-n-slate-12'
              : 'bg-n-slate-3 text-n-slate-11'
          "
          :data-etiqueta="etiqueta"
        >
          <span
            v-if="etiqueta === 'NO_AR'"
            class="rounded-full size-2 bg-n-teal-9"
            aria-hidden="true"
          />
          {{ $t(`INSTAGRAM_PORTAS.PERGUNTAS.ETIQUETA.${etiqueta}`) }}
        </span>
      </div>
      <p
        v-if="apoio"
        class="m-0 text-sm leading-relaxed text-n-slate-11 text-pretty"
        :class="{ 'mt-2 sm:mt-0': etiqueta }"
      >
        {{ apoio }}
      </p>
    </header>

    <!-- Mudar as perguntas, e as versões mais curtas depois de uma recusa -->
    <template v-if="mudando">
      <AvisoDaJornada
        v-if="tela === TELAS.RECUSOU"
        alerta
        data-recusou
        :titulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.RECUSOU.TITULO')"
        :texto="
          quemEscreve
            ? $t('INSTAGRAM_PORTAS.PERGUNTAS.RECUSOU.TEXTO', {
                agente: quemEscreve,
              })
            : $t('INSTAGRAM_PORTAS.PERGUNTAS.RECUSOU.TEXTO_EQUIPE')
        "
      />
      <MudarPerguntas
        :key="tela === TELAS.RECUSOU ? 'curtas' : 'minhas'"
        ref="editor"
        :iniciais="perguntas"
        :curtas="tela === TELAS.RECUSOU"
        :de-antes="tela === TELAS.RECUSOU ? dados.daqui : dados.de_antes"
        :rotulo-de-antes="
          tela === TELAS.RECUSOU
            ? $t('INSTAGRAM_PORTAS.PERGUNTAS.RECUSOU.VOLTAR')
            : $t('INSTAGRAM_PORTAS.PERGUNTAS.MUDANDO.AS_DE_ANTES')
        "
        :aceitas="aceitas"
        :agente="quemEscreve"
        :pode-escrever="dados.pode_escrever && tela !== TELAS.RECUSOU"
        :escrever-outras="escreverOutras"
        :salvar="salvarMudanca"
        @mudou="campos = $event"
        @escrevendo="iaEscrevendo = $event"
        @escreveu="iaEscreveu = $event"
        @cancelar="fecharMudanca"
      />
    </template>

    <!-- As que estão no Instagram ou as que estão aqui -->
    <EscolherConjunto
      v-else-if="comparando"
      :conjuntos="[
        {
          chave: 'la',
          titulo: $t('INSTAGRAM_PORTAS.PERGUNTAS.COMPARAR.AGORA'),
          perguntas: dados.no_instagram,
          botao: $t('INSTAGRAM_PORTAS.PERGUNTAS.JA_TEM.FICAR'),
        },
        {
          chave: 'daqui',
          titulo: tituloDaqui,
          perguntas: dados.daqui,
          botao: usarDaqui,
        },
      ]"
      :esperando="esperando"
      @escolher="usarConjunto"
    />

    <template v-else>
      <!-- Vendo o que já está no Instagram -->
      <template v-if="tela === TELAS.LENDO">
        <p
          class="flex items-center gap-2 m-0 text-sm font-medium text-n-slate-12"
          role="status"
          data-lendo
        >
          <span
            class="i-lucide-loader-circle size-4 animate-spin motion-reduce:animate-none"
            aria-hidden="true"
          />
          {{ $t('INSTAGRAM_PORTAS.PERGUNTAS.LENDO') }}
        </p>
        <div class="flex flex-col gap-2" aria-hidden="true">
          <div
            v-for="largura in ['w-2/3', 'w-1/2', 'w-3/5']"
            :key="largura"
            class="flex items-center h-12 px-3.5 rounded-xl ring-1 ring-inset ring-n-weak"
          >
            <span class="h-4 rounded-lg bg-n-slate-3" :class="largura" />
          </div>
        </div>
      </template>

      <!-- Não deu para ler: sem ler, nada é publicado -->
      <AvisoDaJornada
        v-else-if="tela === TELAS.NAO_LEU"
        data-nao-leu
        :titulo="
          falhasDaLeitura > 1
            ? $t('INSTAGRAM_PORTAS.PERGUNTAS.NAO_LEU.DEMORA')
            : $t('INSTAGRAM_PORTAS.PERGUNTAS.NAO_LEU.TITULO')
        "
        :texto="
          falhasDaLeitura > 1
            ? $t('INSTAGRAM_PORTAS.PERGUNTAS.NAO_LEU.DEMORA_TEXTO')
            : $t('INSTAGRAM_PORTAS.PERGUNTAS.NAO_LEU.TEXTO')
        "
      >
        <template #acoes>
          <PedirAjudaAEquipe
            v-if="falhasDaLeitura > 1"
            principal
            motivo="PERGUNTAS_DO_INSTAGRAM"
            prefixo="CANAIS_DE_ATENDIMENTO.CANAL.SUPORTE"
            :caixa="inbox"
          />
          <BotaoDaJornada
            icone="i-lucide-refresh-cw"
            :secundario="falhasDaLeitura > 1"
            :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.TENTAR_AGORA')"
            :carregando="relendo"
            data-tentar-agora
            @click="conferir"
          />
        </template>
      </AvisoDaJornada>

      <template v-if="podeMudar && !falha">
        <AvisoDaJornada
          v-if="tela === TELAS.NO_AR && acabouDeEntrar"
          tom="verde"
          data-pronto
          :titulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.PRONTO')"
          :texto="$t('INSTAGRAM_PORTAS.PERGUNTAS.PRONTO_APOIO')"
        />
        <AvisoDaJornada
          v-else-if="tela === TELAS.RETIRADA && acabouDeSair"
          tom="verde"
          data-saiu
          :titulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.TIRANDO.PRONTO')"
          :texto="$t('INSTAGRAM_PORTAS.PERGUNTAS.TIRANDO.PRONTO_APOIO')"
        />
        <!-- Cancelou as mais curtas: as que voltaram são as recusadas -->
        <AvisoDaJornada
          v-else-if="tela === TELAS.SUGESTAO && recusada"
          data-recusadas
          :titulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.RECUSOU.TITULO')"
        />
        <AvisoDaJornada
          v-else-if="tela === TELAS.JA_TEM"
          tom="azul"
          icone="i-lucide-message-circle"
          data-ja-tem
          :titulo="
            $t(
              'INSTAGRAM_PORTAS.PERGUNTAS.JA_TEM.TITULO',
              { n: perguntas.length },
              perguntas.length
            )
          "
          :texto="
            agente
              ? $t(
                  'INSTAGRAM_PORTAS.PERGUNTAS.JA_TEM.TEXTO',
                  { agente },
                  perguntas.length
                )
              : $t(
                  'INSTAGRAM_PORTAS.PERGUNTAS.JA_TEM.TEXTO_EQUIPE',
                  perguntas.length
                )
          "
        />
        <AvisoDaJornada
          v-else-if="tela === TELAS.MUDOU_FORA"
          icone="i-lucide-refresh-cw"
          data-mudou-fora
          :titulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.MUDOU_FORA.TITULO')"
          :texto="$t('INSTAGRAM_PORTAS.PERGUNTAS.MUDOU_FORA.TEXTO')"
        />
        <AvisoDaJornada
          v-else-if="tela === TELAS.NAO_ENTROU"
          icone="i-lucide-clock-3"
          data-nao-entrou
          :titulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.NAO_ENTROU.TITULO')"
          :texto="$t('INSTAGRAM_PORTAS.PERGUNTAS.NAO_ENTROU.TEXTO')"
        >
          <template #acoes>
            <BotaoDaJornada
              icone="i-lucide-refresh-cw"
              :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.TENTAR_AGORA')"
              :carregando="esperando === 'publicar'"
              data-tentar-agora
              @click="mostrar()"
            />
          </template>
        </AvisoDaJornada>
        <AvisoDaJornada
          v-else-if="tela === TELAS.RECUSOU_DE_NOVO"
          alerta
          data-recusou-de-novo
          :titulo="
            dados.recusas > 1
              ? $t('INSTAGRAM_PORTAS.PERGUNTAS.RECUSOU.DE_NOVO')
              : $t('INSTAGRAM_PORTAS.PERGUNTAS.RECUSOU.TITULO')
          "
          :texto="$t('INSTAGRAM_PORTAS.PERGUNTAS.RECUSOU.DE_NOVO_TEXTO')"
        >
          <template #acoes>
            <PedirAjudaAEquipe
              principal
              motivo="PERGUNTAS_DO_INSTAGRAM"
              prefixo="CANAIS_DE_ATENDIMENTO.CANAL.SUPORTE"
              :caixa="inbox"
            />
          </template>
        </AvisoDaJornada>
      </template>

      <p
        v-if="
          mostraIntroducao || (podeMudar && tela === TELAS.SUGESTAO && !agente)
        "
        class="m-0 text-sm leading-relaxed text-n-slate-11 text-pretty"
        data-introducao
      >
        <template v-if="mostraIntroducao">{{ introducao }}</template>
        <template v-if="!agente">{{ ` ${quemResponde}` }}</template>
      </p>
      <p
        v-if="!podeMudar && dados && !noInstagram && mostraLista"
        class="m-0 text-sm leading-relaxed text-n-slate-11 text-pretty"
        data-so-ver-fora
      >
        {{ $t('INSTAGRAM_PORTAS.PERGUNTAS.SO_VER_FORA', { quem: quemMuda }) }}
      </p>

      <ListaDePerguntas v-if="mostraLista" :perguntas="perguntas" />
      <EscolherConjunto
        v-else-if="tela === TELAS.MUDOU_FORA"
        :conjuntos="[
          {
            chave: 'la',
            titulo: $t('INSTAGRAM_PORTAS.PERGUNTAS.COMPARAR.AGORA'),
            perguntas: perguntas,
            botao: $t('INSTAGRAM_PORTAS.PERGUNTAS.MUDOU_FORA.FICAR'),
          },
          {
            chave: 'daqui',
            titulo: $t('INSTAGRAM_PORTAS.PERGUNTAS.MUDOU_FORA.DAQUI'),
            perguntas: dados.daqui,
            botao: $t('INSTAGRAM_PORTAS.PERGUNTAS.MUDOU_FORA.VOLTAR'),
          },
        ]"
        :esperando="esperando"
        @escolher="usarConjunto"
      />

      <p
        v-if="tela === TELAS.NO_AR && !semSaber"
        class="m-0 text-sm leading-relaxed text-n-slate-11"
        data-quem-responde
      >
        {{ quemResponde }}
      </p>
    </template>

    <AvisoDaJornada
      v-if="falha && !mudando"
      :tom="naoTirou ? 'ambar' : 'rubi'"
      icone="i-lucide-circle-alert"
      alerta
      :data-falha="falha.chave"
      :titulo="$t(`INSTAGRAM_PORTAS.PERGUNTAS.${falha.chave}.TITULO`)"
      :texto="$t(`INSTAGRAM_PORTAS.PERGUNTAS.${falha.chave}.TEXTO`)"
    >
      <template #acoes>
        <BotaoDaJornada
          icone="i-lucide-refresh-cw"
          :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.TENTAR')"
          :carregando="Boolean(esperando)"
          data-tentar-de-novo
          @click="falha.repetir()"
        />
      </template>
    </AvisoDaJornada>

    <template v-if="podeMudar && !mudando && !comparando && dados">
      <template v-if="tela === TELAS.SUGESTAO || tela === TELAS.RETIRADA">
        <p
          v-if="tela === TELAS.SUGESTAO && !dados.no_instagram?.length"
          class="flex items-start gap-2.5 m-0 text-sm leading-relaxed text-n-slate-12"
          data-no-lugar
        >
          <span
            class="i-lucide-info size-4 mt-0.5 shrink-0 text-n-blue-11"
            aria-hidden="true"
          />
          {{ $t('INSTAGRAM_PORTAS.PERGUNTAS.NO_LUGAR') }}
        </p>
        <div class="flex flex-col gap-3 sm:flex-row sm:flex-wrap">
          <!-- Mostrar de novo as mesmas seria outra recusa: primeiro, mudar -->
          <BotaoDaJornada
            v-if="recusada"
            icone="i-lucide-pencil"
            :secundario="Boolean(falha)"
            :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.MUDAR')"
            :disabled="Boolean(esperando)"
            data-mudar
            @click="abrirMudanca"
          />
          <BotaoDaJornada
            icone="i-lucide-send"
            :secundario="Boolean(falha) || recusada"
            :rotulo="
              tela === TELAS.RETIRADA
                ? $t('INSTAGRAM_PORTAS.PERGUNTAS.MOSTRAR_DE_NOVO')
                : $t('INSTAGRAM_PORTAS.PERGUNTAS.MOSTRAR')
            "
            :carregando="esperando === 'publicar' && !falha"
            :disabled="Boolean(esperando)"
            data-mostrar
            @click="mostrar()"
          />
          <BotaoDaJornada
            v-if="!recusada"
            secundario
            icone="i-lucide-pencil"
            :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.MUDAR')"
            :disabled="Boolean(esperando)"
            data-mudar
            @click="abrirMudanca"
          />
        </div>
        <LinkComIcone
          v-if="tela === TELAS.SUGESTAO && dados.agente.da_para_ter"
          icone="i-lucide-sparkles"
          :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.POR_AGENTE')"
          :para="partes"
          data-por-agente
        />
      </template>
      <BotaoDaJornada
        v-else-if="tela === TELAS.PUBLICANDO"
        class="sm:self-start disabled:!opacity-100"
        carregando
        :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.MOSTRANDO')"
        data-mostrando
      />
      <div
        v-else-if="tela === TELAS.JA_TEM"
        class="flex flex-col gap-3 sm:flex-row sm:flex-wrap"
      >
        <BotaoDaJornada
          icone="i-lucide-check"
          :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.JA_TEM.FICAR')"
          :carregando="esperando === 'la'"
          data-ficar
          @click="ficarComEstas"
        />
        <BotaoDaJornada
          secundario
          :rotulo="verDaqui"
          :disabled="Boolean(esperando)"
          data-comparar
          @click="modo = 'comparar'"
        />
      </div>
      <div
        v-else-if="tela === TELAS.NO_AR"
        class="flex flex-col items-stretch gap-3 sm:flex-row sm:flex-wrap sm:items-center sm:gap-6"
      >
        <BotaoDaJornada
          secundario
          icone="i-lucide-pencil"
          :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.MUDAR')"
          :disabled="Boolean(esperando)"
          data-mudar
          @click="abrirMudanca"
        />
        <LinkComIcone
          v-if="!naoTirou"
          class="sm:self-center"
          :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.TIRAR')"
          data-tirar
          @click="abrirTirar"
        />
      </div>
      <LinkComIcone
        v-else-if="[TELAS.NAO_ENTROU, TELAS.RECUSOU_DE_NOVO].includes(tela)"
        icone="i-lucide-pencil"
        :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.MUDAR')"
        data-mudar
        @click="abrirMudanca"
      />
    </template>

    <!-- Escondido, e não desmontado, enquanto a pessoa edita: cancelar não faz a dúvida sumir -->
    <AsQueContinuamLa
      v-if="recusada"
      v-show="modo !== 'mudar'"
      :perguntas="dados.no_instagram"
      :conferir="verAsDeLa"
      :tirar="tirar"
    />

    <!-- Sempre montado: o leitor de tela só lê a região que muda, não a que nasce cheia. -->
    <span class="sr-only" role="status">
      {{
        tela === TELAS.PUBLICANDO
          ? $t('INSTAGRAM_PORTAS.PERGUNTAS.MOSTRANDO')
          : ''
      }}
    </span>

    <ConfirmarTirar
      v-if="podeMudar"
      ref="confirmarTirar"
      :perguntas="trocadas"
      :mudaram="trocadas.length > 0"
      :tirando="esperando === 'tirar'"
      @tirar="tirarDoInstagram"
    />
  </section>
</template>
