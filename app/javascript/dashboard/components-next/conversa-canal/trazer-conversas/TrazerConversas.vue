<script setup>
// #3326 — trazer para o painel as conversas do período em que o WhatsApp da caixa ficou desconectado. Fica na aba Conexão, e
// só aparece com a caixa conectada e com o motor que declara a função. Sem isso, a aba fica como é hoje (slot).
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import WahaInboxAPI from 'dashboard/api/wahaInbox';
import { useMapGetter } from 'dashboard/composables/store';
import { fusoDaConta } from 'dashboard/helper/fusoDaConta';
import Button from 'dashboard/components-next/button/Button.vue';
import PedirAjudaAEquipe from 'dashboard/routes/dashboard/settings/inbox/canais/conectar/PedirAjudaAEquipe.vue';
import AndamentoDaTrazida from './AndamentoDaTrazida.vue';
import EscolhaDoPeriodo from './EscolhaDoPeriodo.vue';
import ResultadoDaTrazida from './ResultadoDaTrazida.vue';
import { formatNumber } from 'dashboard/components-next/CampaignJourney/localeTag';
import { dia, periodoCompleto, periodoCurto } from './periodo';

const props = defineProps({
  inbox: { type: Object, required: true },
  // A pessoa acabou de reconectar nesta visita.
  acabouDeVoltar: { type: Boolean, default: false },
  // A aba Conexão das configurações. A tela do convite e a do membro têm outro caminho.
  naAba: { type: Boolean, default: false },
  // A tela já tem outro passo principal (#4147): o botão da seção fica de contorno mesmo com a queda registrada.
  discreta: { type: Boolean, default: false },
});
// escolhendo: a pessoa está no meio da escolha, que não pode se perder.
const emit = defineEmits(['verConversas', 'escolhendo']);

const UM_DIA = 24 * 60 * 60;
// Até onde dá para voltar (Waha::Trazidas::LIMITE).
const DIAS_PARA_TRAS = 90;
// De quanto em quanto tempo a tela pergunta como está. Na fila, o pedido espera minutos. Fora destas, não pergunta.
const CONSULTA = { fila: 20000, trazendo: 5000 };
const ANDANDO = Object.keys(CONSULTA);

const { t, locale } = useI18n();
const conta = useMapGetter('accounts/getAccount');
const contaAtual = useMapGetter('getCurrentAccountId');

const funcao = ref(null);
const passo = ref('');
const periodo = ref('');
const diaEscolhido = ref('');
const grupos = ref(false);
const pedindo = ref(false);
const naoDeu = ref(false);
let relogio = null;
let saiu = false;
// Só vale a resposta do pedido mais novo.
let ultimoPedido = 0;

const fuso = computed(() => fusoDaConta(conta.value(contaAtual.value)));
const idioma = computed(() => ({
  fuso: fuso.value,
  locale: locale.value,
  t,
}));
const agora = () => Math.floor(Date.now() / 1000);
const limite = () => agora() - DIAS_PARA_TRAS * UM_DIA;
const isoDoDia = epoch =>
  new Intl.DateTimeFormat('en-CA', { timeZone: fuso.value }).format(
    new Date(epoch * 1000)
  );

const queda = computed(() => funcao.value?.queda || null);
const trazida = computed(() => funcao.value?.trazida || null);
// O mesmo período da última vez, cortado em 90 dias como no servidor. Todo ele mais antigo: não dá para pedir.
const anterior = computed(() => {
  const { de, ate } = trazida.value || {};
  return ate > limite() ? { de: Math.max(de, limite()), ate } : null;
});
const situacao = computed(() => {
  const { situacao: atual = '', trazidas, falharam } = trazida.value || {};
  if (!atual || ANDANDO.includes(atual)) return atual;
  if (atual === 'pronta') {
    // O resultado antigo, ou de antes da última volta, dá lugar ao convite e à aba de sempre.
    if (!trazida.value.recente) return '';
    return !trazidas && falharam ? 'falhou' : atual;
  }
  // Não chegou ao fim. Com mensagens trazidas, há de onde continuar. Sem nenhuma, a falha tem o prazo do resultado (`recente`,
  // Waha::Trazidas::Oferta): 3 dias, ou até a caixa cair e voltar. Depois, a aba de sempre, ou o convite da queda nova.
  if (trazidas) return 'parou';
  return trazida.value.recente ? 'falhou' : '';
});

const escolhido = computed(() => {
  if (periodo.value === 'queda') return queda.value;
  if (periodo.value === 'anterior') return anterior.value;
  if (periodo.value === 'dia') {
    return diaEscolhido.value
      ? { de: Date.parse(`${diaEscolhido.value}T12:00:00Z`) / 1000 }
      : null;
  }
  return periodo.value
    ? { de: agora() - Number(periodo.value) * UM_DIA }
    : null;
});

// O que a aba mostra agora. Vazio: a aba de sempre, com a seção embaixo.
const tela = computed(() => {
  if (!funcao.value?.disponivel) return 'nada';
  if (passo.value) return passo.value;
  if (ANDANDO.includes(situacao.value)) return 'andamento';
  if (situacao.value) return situacao.value;
  return props.acabouDeVoltar && queda.value ? 'convite' : '';
});

// Cada consulta espera a resposta da anterior, e a aba escondida não consulta.
const agendar = (ritmo = trazida.value?.situacao) => {
  clearTimeout(relogio);
  if (saiu || !ANDANDO.includes(ritmo)) return;
  relogio = setTimeout(() => {
    if (document.hidden) agendar(ritmo);
    // eslint-disable-next-line no-use-before-define
    else consultar();
  }, CONSULTA[ritmo]);
};
const consultar = async () => {
  ultimoPedido += 1;
  const pedido = ultimoPedido;
  let ritmo;
  try {
    const { data } = await WahaInboxAPI.trazida(props.inbox.id);
    if (pedido !== ultimoPedido) return;
    // No meio do trabalho, o motor ou a caixa pode sumir por um instante: fica o que havia, e a tela continua acompanhando.
    if (!data.disponivel && ANDANDO.includes(situacao.value)) ritmo = 'fila';
    else funcao.value = data;
  } catch {
    // Sem resposta, fica o que havia. Na primeira vez, a aba é a de sempre.
  }
  if (pedido === ultimoPedido) agendar(ritmo);
};

const abrirConfirmacao = () => {
  naoDeu.value = false;
  passo.value = 'confirma';
};
// O período e os grupos de antes só vêm escolhidos para quem está vendo o resultado e quer trazer de novo.
const limparEscolha = () => {
  const deNovo = Boolean(!queda.value && trazida.value?.recente);
  periodo.value = deNovo && anterior.value ? 'anterior' : '';
  if (queda.value) periodo.value = 'queda';
  diaEscolhido.value = '';
  grupos.value =
    deNovo && trazida.value.grupos && Boolean(funcao.value.recebe_grupos);
};
const escolherPeriodo = () => {
  limparEscolha();
  passo.value = 'escolha';
};
// Com a queda registrada, ou trazendo de novo, o período já está escolhido e a pessoa só confirma.
const comecar = () => {
  limparEscolha();
  if (periodo.value) abrirConfirmacao();
  else passo.value = 'escolha';
};
const agoraNao = () => {
  passo.value = 'depois';
};

const pedir = async chamada => {
  pedindo.value = true;
  naoDeu.value = false;
  ultimoPedido += 1;
  try {
    const { data } = await chamada();
    funcao.value = data;
    passo.value = '';
    agendar();
  } catch (erro) {
    naoDeu.value = true;
    // O servidor recusou: a caixa caiu, ou outra pessoa já trouxe este período. A tela passa a mostrar como está agora.
    if (erro?.response?.status === 422) await consultar();
  } finally {
    pedindo.value = false;
  }
};
const trazer = () =>
  pedir(() =>
    WahaInboxAPI.trazer(props.inbox.id, {
      periodo: periodo.value,
      dia: diaEscolhido.value,
      grupos: grupos.value,
    })
  );
// A que chegou ao fim sem trazer nada não tem de onde continuar: é pedir o mesmo período outra vez.
const continuar = () =>
  pedir(() =>
    trazida.value.situacao === 'pronta'
      ? WahaInboxAPI.trazer(props.inbox.id, {
          periodo: 'anterior',
          grupos: trazida.value.grupos,
        })
      : WahaInboxAPI.continuar(props.inbox.id)
  );

const mensagensTrazidas = computed(() =>
  t(
    'CONVERSA_CANAL.TRAZER_CONVERSAS.ANDAMENTO.MENSAGENS',
    { n: formatNumber(trazida.value.trazidas, locale.value) },
    trazida.value.trazidas
  )
);

// O período que a pessoa confirmava deixou de existir: ver `pedir`.
watch(escolhido, existe => {
  if (existe || passo.value !== 'confirma') return;
  passo.value = '';
  naoDeu.value = false;
});

// Trocou de passo: o leitor de tela e o teclado vão para o título novo.
watch(passo, async novo => {
  emit('escolhendo', ['escolha', 'confirma'].includes(novo));
  await nextTick();
  const titulo = document.querySelector('[data-trazer] h3');
  titulo?.setAttribute('tabindex', '-1');
  titulo?.focus({ preventScroll: true });
});

onMounted(consultar);
onBeforeUnmount(() => {
  emit('escolhendo', false);
  saiu = true;
  clearTimeout(relogio);
});
</script>

<template>
  <slot v-if="tela === 'nada'" />

  <template v-else-if="tela === '' || tela === 'depois'">
    <slot :adiou="tela === 'depois'" />
    <section
      data-trazer="secao"
      class="flex flex-col gap-3 p-4 border sm:flex-row sm:items-center rounded-xl border-n-weak"
    >
      <div class="flex-1 min-w-0">
        <h3 class="mb-1 text-sm font-medium text-n-slate-12">
          {{ t('CONVERSA_CANAL.TRAZER_CONVERSAS.SECAO.TITULO') }}
        </h3>
        <p class="mb-0 text-sm text-n-slate-11">
          {{
            queda
              ? t('CONVERSA_CANAL.TRAZER_CONVERSAS.SECAO.FALTAM', {
                  periodo: periodoCurto(queda, idioma),
                })
              : t('CONVERSA_CANAL.TRAZER_CONVERSAS.SECAO.TEXTO')
          }}
        </p>
      </div>
      <Button
        class="min-h-11 shrink-0"
        :variant="queda && !discreta ? 'solid' : 'outline'"
        :color="queda && !discreta ? 'blue' : 'slate'"
        :label="t('CONVERSA_CANAL.TRAZER_CONVERSAS.SECAO.BOTAO')"
        @click="comecar"
      />
    </section>
  </template>

  <div
    v-else
    :data-trazer="tela"
    class="px-4 py-5 border rounded-lg sm:py-8 border-n-weak [&_h3]:outline-none [&_h3]:text-balance"
    :class="{ 'max-sm:border-0 max-sm:p-0': tela === 'escolha' }"
  >
    <div
      v-if="tela === 'convite'"
      class="flex flex-col items-center gap-3 text-center"
    >
      <span
        class="size-8 text-n-teal-11 i-lucide-circle-check"
        aria-hidden="true"
      />
      <h3 role="status" class="mb-0 text-base font-medium text-n-slate-12">
        {{ t('CONVERSA_CANAL.TRAZER_CONVERSAS.CONVITE.TITULO') }}
      </h3>
      <p class="max-w-md mb-1 text-sm text-n-slate-12">
        {{
          t('CONVERSA_CANAL.TRAZER_CONVERSAS.CONVITE.TEXTO', {
            periodo: periodoCurto(queda, idioma),
          })
        }}
      </p>
      <div
        class="flex flex-col w-full gap-2 sm:w-auto sm:flex-row-reverse sm:justify-center"
      >
        <Button
          class="min-h-11"
          :label="t('CONVERSA_CANAL.TRAZER_CONVERSAS.CONVITE.TRAZER')"
          @click="comecar"
        />
        <Button
          class="min-h-11"
          variant="ghost"
          color="slate"
          :label="t('CONVERSA_CANAL.TRAZER_CONVERSAS.CONVITE.AGORA_NAO')"
          @click="agoraNao"
        />
      </div>
    </div>

    <EscolhaDoPeriodo
      v-else-if="tela === 'escolha'"
      v-model:periodo="periodo"
      v-model:dia="diaEscolhido"
      v-model:grupos="grupos"
      :tem-queda="Boolean(queda)"
      :tem-anterior="Boolean(anterior && !queda)"
      :tem-grupos="Boolean(funcao.recebe_grupos)"
      :periodo-escolhido="escolhido ? periodoCompleto(escolhido, idioma) : ''"
      :primeiro-dia="isoDoDia(limite())"
      :ultimo-dia="isoDoDia(agora())"
      @continuar="abrirConfirmacao"
      @voltar="passo = ''"
    />

    <div
      v-else-if="tela === 'confirma'"
      class="flex flex-col items-center gap-4 text-center"
    >
      <h3 class="max-w-md mb-0 text-base font-medium text-n-slate-12">
        {{
          t('CONVERSA_CANAL.TRAZER_CONVERSAS.CONFIRMA.TITULO', {
            periodo: periodoCurto(escolhido, idioma),
          })
        }}
      </h3>
      <ul
        class="flex flex-col max-w-md gap-2 p-0 m-0 text-sm list-none text-start text-n-slate-12"
      >
        <li
          v-for="frase in [
            t('CONVERSA_CANAL.TRAZER_CONVERSAS.CONFIRMA.NENHUM_CLIENTE'),
            t('CONVERSA_CANAL.TRAZER_CONVERSAS.CONFIRMA.NINGUEM'),
            t('CONVERSA_CANAL.TRAZER_CONVERSAS.CONFIRMA.DATA'),
          ]"
          :key="frase"
          class="flex gap-2"
        >
          <span
            class="i-lucide-check mt-0.5 size-4 shrink-0 text-n-teal-11"
            aria-hidden="true"
          />
          {{ frase }}
        </li>
        <li class="flex gap-2">
          <span
            class="mt-0.5 size-4 shrink-0"
            :class="
              grupos
                ? 'i-lucide-check text-n-teal-11'
                : 'i-lucide-minus text-n-slate-11'
            "
            aria-hidden="true"
          />
          {{
            grupos
              ? t('CONVERSA_CANAL.TRAZER_CONVERSAS.CONFIRMA.COM_GRUPOS')
              : t('CONVERSA_CANAL.TRAZER_CONVERSAS.CONFIRMA.SEM_GRUPOS')
          }}
        </li>
        <li class="flex gap-2">
          <span
            class="i-lucide-minus mt-0.5 size-4 shrink-0 text-n-slate-11"
            aria-hidden="true"
          />
          {{ t('CONVERSA_CANAL.TRAZER_CONVERSAS.CONFIRMA.ARQUIVO_GRANDE') }}
        </li>
      </ul>
      <Button
        class="min-h-11"
        variant="link"
        :label="
          funcao.recebe_grupos
            ? t('CONVERSA_CANAL.TRAZER_CONVERSAS.CONFIRMA.MUDAR_COM_GRUPOS')
            : t('CONVERSA_CANAL.TRAZER_CONVERSAS.CONFIRMA.MUDAR')
        "
        @click="passo = 'escolha'"
      />
      <div
        v-if="naoDeu"
        role="alert"
        class="w-full max-w-md px-4 py-3 text-sm rounded-lg bg-n-ruby-3 text-n-slate-12"
      >
        <p class="mb-1 font-medium text-n-ruby-11">
          {{ t('CONVERSA_CANAL.TRAZER_CONVERSAS.CONFIRMA.NAO_DEU') }}
        </p>
        <p class="mb-0 text-balance">
          {{ t('CONVERSA_CANAL.TRAZER_CONVERSAS.CONFIRMA.NAO_DEU_AJUDA') }}
        </p>
        <PedirAjudaAEquipe
          discreto
          motivo="TRAZER_CONVERSAS"
          prefixo="CANAIS_DE_ATENDIMENTO.AJUDA_DO_CANAL"
          :caixa="inbox"
        />
      </div>
      <div
        class="flex flex-col w-full gap-2 sm:w-auto sm:flex-row-reverse sm:justify-center"
      >
        <Button
          class="min-h-11"
          :is-loading="pedindo"
          :label="t('CONVERSA_CANAL.TRAZER_CONVERSAS.CONFIRMA.TRAZER')"
          @click="trazer"
        />
        <Button
          class="min-h-11"
          variant="ghost"
          color="slate"
          :label="t('CONVERSA_CANAL.TRAZER_CONVERSAS.CONFIRMA.VOLTAR')"
          @click="passo = ''"
        />
      </div>
    </div>

    <AndamentoDaTrazida
      v-else-if="tela === 'andamento'"
      :trazida="trazida"
      :fuso="fuso"
      :caixa="naAba ? inbox.name : ''"
      @ver-conversas="emit('verConversas')"
    />

    <ResultadoDaTrazida
      v-else-if="tela === 'pronta'"
      :trazida="trazida"
      @ver-conversas="emit('verConversas')"
      @de-novo="comecar"
      @outro-periodo="escolherPeriodo"
    />

    <div v-else class="flex flex-col items-center gap-3 text-center">
      <span
        class="size-8 text-n-amber-11 i-lucide-triangle-alert"
        aria-hidden="true"
      />
      <h3 role="alert" class="mb-0 text-base font-medium text-n-slate-12">
        {{
          tela === 'parou'
            ? t('CONVERSA_CANAL.TRAZER_CONVERSAS.FALHA.PAROU')
            : t('CONVERSA_CANAL.TRAZER_CONVERSAS.FALHA.TITULO')
        }}
      </h3>
      <p class="max-w-md mb-1 text-sm text-balance text-n-slate-12">
        {{
          tela === 'parou'
            ? t('CONVERSA_CANAL.TRAZER_CONVERSAS.FALHA.PAROU_TEXTO', {
                mensagens: mensagensTrazidas,
                dia: dia(trazida.chegou_em, idioma),
              })
            : t('CONVERSA_CANAL.TRAZER_CONVERSAS.FALHA.TEXTO')
        }}
      </p>
      <div
        class="flex flex-col w-full gap-2 sm:w-auto sm:flex-row-reverse sm:justify-center"
      >
        <Button
          class="min-h-11"
          :is-loading="pedindo"
          :label="
            tela === 'parou'
              ? t('CONVERSA_CANAL.TRAZER_CONVERSAS.FALHA.CONTINUAR')
              : t('CONVERSA_CANAL.TRAZER_CONVERSAS.FALHA.TENTAR')
          "
          @click="continuar"
        />
        <Button
          class="min-h-11"
          variant="ghost"
          color="slate"
          :label="t('CONVERSA_CANAL.TRAZER_CONVERSAS.PRONTO.OUTRO')"
          @click="escolherPeriodo"
        />
      </div>
      <p
        :role="naoDeu ? 'alert' : undefined"
        class="max-w-md mb-0 text-sm text-balance"
        :class="naoDeu ? 'font-medium text-n-ruby-11' : 'text-n-slate-11'"
      >
        {{
          naoDeu
            ? t('CONVERSA_CANAL.TRAZER_CONVERSAS.CONFIRMA.NAO_DEU_AJUDA')
            : t('CONVERSA_CANAL.TRAZER_CONVERSAS.FALHA.AJUDA')
        }}
      </p>
      <PedirAjudaAEquipe
        discreto
        motivo="TRAZER_CONVERSAS"
        prefixo="CANAIS_DE_ATENDIMENTO.AJUDA_DO_CANAL"
        :caixa="inbox"
      />
    </div>
  </div>
</template>
