<script setup>
import { ref, computed, onMounted, onBeforeUnmount } from 'vue';
import { useI18n, I18nT } from 'vue-i18n';
import { useRouter } from 'vue-router';
import AutonomiaGuideAPI from 'dashboard/api/autonomiaGuide';
import { useMapGetter } from 'dashboard/composables/store';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import GuideRevisaoMotivos from './GuideRevisaoMotivos.vue';

// #3158 (B8b) — o cartão da revisão de conversas em lote: o andamento
// enquanto lê e, no fim, os motivos agrupados. Busca a revisão pelo id, então
// continua igual ao fechar e reabrir o Guia. Para parar, a pessoa escreve no
// Guia (#3143): o cartão não tem botão Parar. Acima de 300, oferece ler mais;
// quando a falha é nossa (ou a IA da conta desligou), continua de onde parou.
const props = defineProps({
  revisaoId: {
    type: Number,
    required: true,
  },
  // Os pedidos que o Guia já respondeu nesta conversa.
  respondidos: {
    type: Array,
    default: () => [],
  },
});

// #4082 — a leitura terminou e o Guia já responde por ela: leva o pedido em que a
// resposta chega. `respondeu`: a resposta já está guardada, e o pedido venceu.
const emit = defineEmits(['concluiu', 'respondeu']);

const { t } = useI18n();
const router = useRouter();
const accountId = useMapGetter('getCurrentAccountId');
// Quem liga a IA da conta: o administrador, ou a função com integration_manage.
const ligaAIa = usePermissionGranted('integration_manage');

const ANDANDO = ['na_fila', 'rodando'];
const POR_VEZ = 300;
const INTERVALO = 3000;
// Erro do servidor: espera o dobro a cada vez, até 30 s.
const INTERVALO_MAXIMO = 30000;

const revisao = ref(null);
const carregando = ref(true);
// O que impediu de carregar: 'rede' (tenta de novo), 'sessao' (recarregar a
// página) ou 'sumiu' (a revisão não está mais disponível). '' quando carregou.
const falhaAoCarregar = ref('');
const continuando = ref(false);
const erro = ref('');
let relogio = null;
let desmontado = false;
let errosSeguidos = 0;
const desatualizada = ref(false);

const status = computed(() => revisao.value?.status);
const andando = computed(() => ANDANDO.includes(status.value));
const lidos = computed(() => {
  const { lidas = 0, falhas = 0 } = revisao.value || {};
  return lidas + falhas;
});
const naFila = computed(() => status.value === 'na_fila' && lidos.value === 0);
const progresso = computed(() => {
  const limite = revisao.value?.limite || 0;
  return limite ? Math.min(100, Math.round((lidos.value / limite) * 100)) : 0;
});

const diaMes = iso => {
  const [, mes, dia] = String(iso || '').split('-');
  return dia && mes ? `${dia}/${mes}` : '';
};

// Sem os dois dias (conversas que a IA separou de outro jeito), fica só o título.
const cabecalho = computed(() => {
  const { titulo, de, ate } = revisao.value;
  if (!de || !ate) return titulo;
  return t('AUTONOMIA_GUIDE.REVISAO.CABECALHO', {
    titulo,
    de: diaMes(de),
    ate: diaMes(ate),
  });
});

const categorias = computed(() => revisao.value?.categorias || []);
const falhou = computed(() => status.value === 'falhou');
// #4082 — a resposta do Guia já conta o que mais pesou: o cartão não repete, e fica
// com a lista para abrir as conversas.
const respondida = computed(() =>
  props.respondidos.includes(revisao.value?.resposta)
);
// Número com separador de milhar ("1.200").
const num = valor => Number(valor || 0).toLocaleString();
// Depois de "Ler mais", o andamento diz também quantas foram escolhidas.
const chaveLendo = computed(() =>
  revisao.value.total > revisao.value.limite
    ? 'AUTONOMIA_GUIDE.REVISAO.LENDO_DE_TOTAL'
    : 'AUTONOMIA_GUIDE.REVISAO.LENDO'
);
// A plataforma desligou os agentes de IA da conta: continuar não adianta.
const desligada = computed(
  () => falhou.value && revisao.value.motivo === 'desligada'
);
const semIa = computed(
  () => falhou.value && revisao.value.motivo === 'sem_chave'
);
const ligarPrimeiro = computed(() => semIa.value && ligaAIa.value);

// Uma linha de situação, na voz do Guia, com a cor e o ícone do desfecho.
const ATENCAO = { cor: 'text-n-amber-11', icone: 'i-lucide-circle-alert' };
const OK = { cor: 'text-n-teal-11', icone: 'i-lucide-circle-check' };
const ERRO = { cor: 'text-n-ruby-11', icone: 'i-lucide-circle-x' };
const desfecho = computed(() => {
  const r = revisao.value;
  const n = {
    lidas: num(r.lidas),
    lidos: num(lidos.value),
    limite: num(r.limite),
    total: num(r.total),
  };
  if (status.value === 'parada')
    return {
      texto: t('AUTONOMIA_GUIDE.REVISAO.DESFECHO.PARADA', n),
      cor: 'text-n-slate-11',
      icone: 'i-lucide-circle-pause',
    };
  if (semIa.value) {
    const chave = ligaAIa.value ? 'SEM_CHAVE_ADMIN' : 'SEM_CHAVE';
    return { texto: t(`AUTONOMIA_GUIDE.REVISAO.DESFECHO.${chave}`), ...ERRO };
  }
  if (desligada.value)
    return { texto: t('AUTONOMIA_GUIDE.REVISAO.DESFECHO.DESLIGADA'), ...ERRO };
  if (falhou.value) {
    const chave = categorias.value.length ? 'FALHOU' : 'FALHOU_NO_COMECO';
    return {
      texto: t(`AUTONOMIA_GUIDE.REVISAO.DESFECHO.${chave}`, n),
      ...ERRO,
    };
  }
  if (r.faltam > 0)
    return { texto: t('AUTONOMIA_GUIDE.REVISAO.DESFECHO.NO_MAXIMO', n), ...OK };
  if (r.falhas > 0)
    return {
      texto: t('AUTONOMIA_GUIDE.REVISAO.DESFECHO.COM_FALHAS', n),
      ...ATENCAO,
    };
  return {
    texto: t(
      'AUTONOMIA_GUIDE.REVISAO.DESFECHO.CONCLUIDA',
      { count: r.lidas },
      r.lidas
    ),
    ...OK,
  };
});

// A frase de quem terminou a vez: o que mais pesou, em até três motivos, cada
// um em negrito (o nome vem da IA, com qualquer gênero). Acima de 300, a
// mesma frase vale para as que já leu, antes da oferta de ler mais.
const NOMES_DA_CONCLUSAO = ['primeiro', 'segundo', 'terceiro'];
const conclusao = computed(() => {
  const r = revisao.value;
  if (status.value !== 'concluida' || respondida.value) return null;
  const nomes = categorias.value
    .filter(c => !c.outros)
    .map(c => c.nome)
    .slice(0, 3);
  if (!nomes.length) return null;
  const prefixo = r.faltam > 0 ? 'PARCIAL' : 'CONCLUSAO';
  const quantos = ['UM', 'DOIS', 'TRES'][nomes.length - 1];
  return {
    chave: `AUTONOMIA_GUIDE.REVISAO.${prefixo}_${quantos}`,
    nomes: NOMES_DA_CONCLUSAO.slice(0, nomes.length).map((slot, i) => ({
      slot,
      nome: nomes[i],
    })),
  };
});

const aLer = computed(() => Math.min(revisao.value?.faltam || 0, POR_VEZ));
const rotuloLerMais = computed(() => {
  const { faltam } = revisao.value;
  return faltam > POR_VEZ
    ? t('AUTONOMIA_GUIDE.REVISAO.LER_MAIS', { count: POR_VEZ }, POR_VEZ)
    : t('AUTONOMIA_GUIDE.REVISAO.LER_FALTAM', { count: faltam }, faltam);
});
const ofereceLerMais = computed(
  () => status.value === 'concluida' && revisao.value.faltam > 0
);

const parar = () => {
  if (relogio) clearTimeout(relogio);
  relogio = null;
};

// 401: a sessão caiu, só recarregar resolve. Outro 4xx (a revisão não existe
// mais, sem acesso) não melhora tentando. Erro do servidor, e os 4xx de
// "espere um pouco" (408, 425, 429), tentam de novo, cada vez mais devagar.
const ESPERE_UM_POUCO = [408, 425, 429];
const semVolta = error => {
  const codigo = error?.response?.status || 0;
  if (codigo === 401) return 'sessao';
  if (codigo >= 400 && codigo < 500 && !ESPERE_UM_POUCO.includes(codigo))
    return 'sumiu';
  return '';
};

const buscar = async () => {
  let intervalo = INTERVALO;
  try {
    const { data } = await AutonomiaGuideAPI.revisao(props.revisaoId);
    if (desmontado) return;
    revisao.value = data;
    falhaAoCarregar.value = '';
    errosSeguidos = 0;
    desatualizada.value = false;
    if (data.conclusao) emit('concluiu', data.conclusao);
    else if (data.resposta) emit('respondeu', data.resposta);
  } catch (error) {
    // Sem a revisão, ou sem volta (4xx): diz o que houve. Sem isto o cartão
    // seguiria girando "Lendo" para sempre.
    const causa = semVolta(error);
    if (causa) {
      falhaAoCarregar.value = causa;
      parar();
      return;
    }
    if (!revisao.value) falhaAoCarregar.value = 'rede';
    errosSeguidos += 1;
    // Três falhas seguidas com o cartão na tela: o número parou de andar, e a
    // pessoa precisa saber que é a conexão, e que o cartão tenta sozinho.
    desatualizada.value = errosSeguidos >= 3;
    intervalo = Math.min(INTERVALO * 2 ** errosSeguidos, INTERVALO_MAXIMO);
  } finally {
    carregando.value = false;
  }
  parar();
  if (!desmontado && andando.value) relogio = setTimeout(buscar, intervalo);
};

const tentarDeNovo = () => {
  // A espera do erro anterior não pode buscar junto.
  parar();
  carregando.value = true;
  falhaAoCarregar.value = '';
  buscar();
};

const recarregar = () => window.location.reload();

const abrirIa = () =>
  router.push({
    name: 'settings_applications_integration',
    params: { accountId: accountId.value, integration_id: 'crm_kanban_ai' },
  });

const continuar = async () => {
  if (continuando.value) return;
  continuando.value = true;
  erro.value = '';
  try {
    const { data } = await AutonomiaGuideAPI.continuarRevisao(props.revisaoId);
    revisao.value = data;
    parar();
    relogio = setTimeout(buscar, INTERVALO);
  } catch (error) {
    erro.value =
      error?.response?.data?.error === 'outra_andando'
        ? t('AUTONOMIA_GUIDE.REVISAO.CONTINUAR_OUTRA')
        : t('AUTONOMIA_GUIDE.REVISAO.CONTINUAR_FALHOU');
  } finally {
    continuando.value = false;
  }
};

onMounted(buscar);
onBeforeUnmount(() => {
  desmontado = true;
  parar();
});
</script>

<template>
  <div
    class="rounded-xl border border-n-weak bg-n-solid-1 p-4 flex flex-col gap-3"
    data-revisao
  >
    <p
      v-if="carregando"
      class="flex items-center gap-2 mb-0 text-sm text-n-slate-11"
      role="status"
    >
      <Spinner :size="16" class="shrink-0" />
      {{ t('AUTONOMIA_GUIDE.REVISAO.CARREGANDO') }}
    </p>
    <template v-else-if="falhaAoCarregar === 'sessao'">
      <p class="mb-0 text-sm text-n-ruby-11" role="alert">
        {{ t('AUTONOMIA_GUIDE.REVISAO.SESSAO_TERMINOU') }}
      </p>
      <Button
        sm
        class="min-h-11 self-start"
        :label="t('AUTONOMIA_GUIDE.REVISAO.RECARREGAR')"
        @click="recarregar"
      />
    </template>
    <p
      v-else-if="falhaAoCarregar === 'sumiu'"
      class="mb-0 text-sm text-n-slate-11"
      role="alert"
    >
      {{ t('AUTONOMIA_GUIDE.REVISAO.NAO_DISPONIVEL') }}
    </p>
    <template v-else-if="falhaAoCarregar === 'rede'">
      <p class="mb-0 text-sm text-n-ruby-11" role="alert">
        {{ t('AUTONOMIA_GUIDE.REVISAO.NAO_CARREGOU') }}
      </p>
      <Button
        sm
        class="min-h-11 self-start"
        :label="t('AUTONOMIA_GUIDE.REVISAO.TENTAR_DE_NOVO')"
        @click="tentarDeNovo"
      />
    </template>
    <template v-else-if="revisao">
      <p class="mb-0 text-xs text-n-slate-11 break-words">{{ cabecalho }}</p>
      <template v-if="andando">
        <!-- Sem role="status": o número muda a cada 3 s, e o leitor de tela
        anunciaria sem parar. Anuncia só o desfecho. -->
        <p class="flex items-center gap-2 mb-0 text-sm text-n-slate-12">
          <Spinner :size="16" class="shrink-0 text-n-brand" />
          {{
            naFila
              ? t('AUTONOMIA_GUIDE.REVISAO.NA_FILA')
              : t(chaveLendo, {
                  lidas: num(lidos),
                  limite: num(revisao.limite),
                  total: num(revisao.total),
                })
          }}
        </p>
        <div
          class="h-1.5 w-full rounded-full bg-n-alpha-2"
          role="progressbar"
          :aria-valuenow="progresso"
          aria-valuemin="0"
          aria-valuemax="100"
          :aria-label="t('AUTONOMIA_GUIDE.REVISAO.PROGRESSO')"
        >
          <div
            class="h-1.5 rounded-full bg-n-brand"
            :style="{ width: `${progresso}%` }"
          />
        </div>
        <p class="mb-0 text-xs text-n-slate-11">
          {{ t('AUTONOMIA_GUIDE.REVISAO.PODE_FECHAR') }}
        </p>
        <p
          v-if="desatualizada"
          class="mb-0 text-xs text-n-amber-11"
          role="status"
        >
          {{ t('AUTONOMIA_GUIDE.REVISAO.DESATUALIZADA') }}
        </p>
      </template>
      <template v-else>
        <p
          class="flex items-start gap-2 mb-0 text-sm"
          :class="desfecho.cor"
          role="status"
        >
          <span
            class="size-4 mt-0.5 shrink-0"
            :class="desfecho.icone"
            aria-hidden="true"
          />
          {{ desfecho.texto }}
        </p>
        <!-- IA desligada, para quem liga: ligar vem primeiro, e continuar
        antes disso pararia de novo. -->
        <div v-if="falhou && !desligada" class="flex flex-wrap gap-2">
          <Button
            v-if="ligarPrimeiro"
            sm
            class="min-h-11"
            icon="i-lucide-settings"
            :label="t('AUTONOMIA_GUIDE.REVISAO.ABRIR_IA')"
            @click="abrirIa"
          />
          <Button
            sm
            :slate="ligarPrimeiro"
            :faded="ligarPrimeiro"
            class="min-h-11"
            icon="i-lucide-play"
            :label="t('AUTONOMIA_GUIDE.REVISAO.CONTINUAR_DE_ONDE_PAROU')"
            :is-loading="continuando"
            @click="continuar"
          />
        </div>
        <p
          v-if="falhou && erro"
          class="mb-0 text-sm text-n-ruby-11"
          role="alert"
        >
          {{ erro }}
        </p>
        <p
          v-if="status === 'parada' && categorias.length"
          class="mb-0 text-sm leading-6 text-n-slate-12"
        >
          {{ t('AUTONOMIA_GUIDE.REVISAO.PARADA_FRASE') }}
        </p>
        <I18nT
          v-if="conclusao"
          :keypath="conclusao.chave"
          tag="p"
          scope="global"
          class="mb-0 text-base leading-6 font-medium text-n-slate-12"
        >
          <template
            v-for="item in conclusao.nomes"
            :key="item.slot"
            #[item.slot]
          >
            <strong class="font-semibold">{{ item.nome }}</strong>
          </template>
        </I18nT>
        <p
          v-if="status === 'concluida' && revisao.falhas > 0"
          class="mb-0 text-sm leading-6 text-n-slate-12"
        >
          {{
            t(
              'AUTONOMIA_GUIDE.REVISAO.CONCLUSAO_PARCIAL',
              { count: revisao.falhas, lidas: revisao.lidas },
              revisao.falhas
            )
          }}
        </p>
      </template>
      <p v-if="revisao.ocultas > 0" class="mb-0 text-xs text-n-slate-11">
        {{
          t(
            'AUTONOMIA_GUIDE.REVISAO.OCULTAS',
            { count: revisao.ocultas },
            revisao.ocultas
          )
        }}
      </p>
      <!-- Os motivos já lidos ficam também enquanto lê mais 300. -->
      <GuideRevisaoMotivos
        v-if="categorias.length"
        :revisao="revisao"
        :sem-titulo="respondida"
      />
      <!-- Só no limite de 300, depois dos motivos: quem pediu para parar não
      vê convite a continuar (mockup c2). -->
      <template v-if="ofereceLerMais">
        <p class="mb-0 text-sm leading-6 text-n-slate-12">
          {{
            t('AUTONOMIA_GUIDE.REVISAO.FALTAM_PERGUNTA', {
              faltam: num(revisao.faltam),
              n: num(aLer),
            })
          }}
        </p>
        <Button
          class="min-h-11 self-start"
          icon="i-lucide-play"
          :label="rotuloLerMais"
          :is-loading="continuando"
          @click="continuar"
        />
      </template>
      <p
        v-if="!falhou && erro"
        class="mb-0 text-sm text-n-ruby-11"
        role="alert"
      >
        {{ erro }}
      </p>
    </template>
  </div>
</template>
