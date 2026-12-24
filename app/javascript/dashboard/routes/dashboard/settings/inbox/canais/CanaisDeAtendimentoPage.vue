<script setup>
// #3614 — Configurações > Canais de atendimento: uma faixa diz em uma linha se tudo está recebendo mensagens; a grade mostra
// cada canal uma vez, com o que tem problema primeiro e ocupando a linha toda. Tudo com o que a lista de caixas já traz; ao
// abrir, a lista é pedida de novo para o estado ser o de agora.
import { computed, onMounted, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import {
  useCanManage,
  usePermissionGranted,
} from 'dashboard/composables/useCanManage';
import { INTEGRATION_MANAGE_PERMISSION } from 'dashboard/constants/permissions';
import { useAgora } from 'dashboard/components-next/conversa-canal/useAgora';
import { normalizar } from 'dashboard/helper/normalizarTexto';
import Button from 'dashboard/components-next/button/Button.vue';
import LogoDoCanal from './LogoDoCanal.vue';
import CanaisHeroi from './CanaisHeroi.vue';
import PedirAjudaAEquipe from './conectar/PedirAjudaAEquipe.vue';
import ComecePorAqui from './ComecePorAqui.vue';
import AvisoDaJornada from './conectar/AvisoDaJornada.vue';
import CartaoDoCanal from './CartaoDoCanal.vue';
import { quemResolve } from './quemResolve';
import { toLocaleTag } from 'dashboard/components-next/CampaignJourney/localeTag';
import ApagarCanalDialog from './ApagarCanalDialog.vue';
import {
  ESTADOS,
  comProblema,
  estadoDoCanal,
  nomeEEndereco,
} from './estadoDoCanal';

// A busca só aparece com muitos canais: com poucos, ela é ruído.
const MINIMO_PARA_BUSCAR = 9;
const CARTOES_DO_ESQUELETO = 3;

const { t, locale } = useI18n();
const store = useStore();
const router = useRouter();
const route = useRoute();
// #3793 PR 7: um link antigo (renovar a chave de uma caixa apagada) traz a pessoa para cá; a lista diz por quê.
// O aviso fica na tela, e o endereço perde o pedido: recarregar não mostra de novo.
// #3910: quem só vê os canais e abriu um endereço de adicionar ou conectar chega com `aviso=so-ver`, e lê a quem pedir.
const avisoDoEndereco = route.query.aviso;
const canalSumiu = ref(avisoDoEndereco === 'canal-sumiu');
onMounted(() => {
  if (!['canal-sumiu', 'so-ver'].includes(avisoDoEndereco)) return;
  const { aviso, ...resto } = route.query;
  router.replace({ query: resto });
});
const agora = useAgora();

const caixas = useMapGetter('inboxes/getInboxes');
const uiFlags = useMapGetter('inboxes/getUIFlags');

// Mexer nos canais (adicionar, apagar, reconectar o WhatsApp do celular): o administrador ou inbox_manage. Quem só vê
// (inbox_view) não tem botão: o cartão diz a quem pedir.
const podeMexer = useCanManage('inbox_manage');
const soVer = ref(avisoDoEndereco === 'so-ver' && !podeMexer.value);
const podeConectar = usePermissionGranted('inbox_manage');
// Entrar de novo num canal que pediu login, o WhatsApp oficial inclusive: integration_manage, como o servidor pede para
// reautorizar uma caixa que já existe. Sem o provider_config o login do oficial segue o cadastro incorporado (#3669, C1).
// Quem não tem a chave lê no cartão a quem pedir.
const podeEntrarPorIntegracao = usePermissionGranted(
  INTEGRATION_MANAGE_PERMISSION
);
// #3794: quem não resolve algum aviso lê o nome de quem resolve, como no topo da tela do canal. A lista de pessoas da
// conta só é pedida para essa pessoa.
const agentes = useMapGetter('agents/getAgents');
const eu = useMapGetter('getCurrentUserID');
onMounted(() => {
  if (podeConectar.value && podeEntrarPorIntegracao.value) return;
  if (!agentes.value?.length) store.dispatch('agents/get');
});
const quemResolveNaConta = computed(() =>
  quemResolve({
    agentes: agentes.value,
    eu: eu.value,
    idioma: toLocaleTag(locale.value),
    t,
  })
);
const falhou = ref(false);
// A Ajuda só aparece no erro depois da segunda tentativa: na primeira, "Carregar de novo" costuma resolver.
const falhas = ref(0);
const carregar = async () => {
  falhou.value = false;
  const deu = await store.dispatch('inboxes/get');
  falhou.value = deu === false;
  falhas.value = falhou.value ? falhas.value + 1 : 0;
};
onMounted(carregar);

const lista = computed(() =>
  [...(caixas.value || [])].sort((a, b) =>
    (a.name || '').localeCompare(b.name || '')
  )
);
const temCanais = computed(() => lista.value.length > 0);
// Esqueleto só quando não há nada para mostrar; com a lista já na memória, ela aparece na hora.
const carregando = computed(
  () => !temCanais.value && Boolean(uiFlags.value?.isFetching)
);
const erroDeCarga = computed(
  () => !temCanais.value && falhou.value && !carregando.value
);

// Cada canal uma vez: o que tem problema primeiro (na ordem de quem resolve), depois os que funcionam, pelo nome.
const cartoes = computed(() => {
  const problemas = comProblema(lista.value);
  const funcionando = lista.value
    .filter(caixa => estadoDoCanal(caixa) === ESTADOS.FUNCIONANDO)
    .map(caixa => ({ caixa, estado: ESTADOS.FUNCIONANDO }));
  return [...problemas, ...funcionando];
});
const contagem = computed(() => {
  const conta = estado =>
    cartoes.value.filter(item => item.estado === estado).length;
  const recebendo = conta(ESTADOS.FUNCIONANDO);
  const consertando = conta(ESTADOS.EM_CONSERTO);
  return {
    recebendo,
    consertando,
    precisam: cartoes.value.length - recebendo - consertando,
  };
});
// Quem não resolve nenhum aviso lê a quem pedir uma vez só, na faixa; quem resolve parte deles lê no cartão.
const naoResolveNada = computed(
  () => !podeConectar.value && !podeEntrarPorIntegracao.value
);

// O canal que mais precisa de quem está olhando e que essa pessoa consegue resolver: vai para o "Comece por aqui".
const resolvePorAqui = (caixa, estado) =>
  estado === ESTADOS.PEDE_LOGIN
    ? podeEntrarPorIntegracao.value
    : podeConectar.value;
const urgente = computed(() =>
  cartoes.value.find(
    ({ caixa, estado }) =>
      estado !== ESTADOS.FUNCIONANDO &&
      estado !== ESTADOS.EM_CONSERTO &&
      resolvePorAqui(caixa, estado)
  )
);

// A frase grande do topo: a situação dos canais, do jeito que a pessoa pergunta ("está tudo funcionando?").
const fraseDoTopo = computed(() => {
  const { recebendo, precisam, consertando } = contagem.value;
  if (precisam)
    // "Precisam de você" só quando há um que a pessoa resolve (o "Comece por aqui"); senão, "precisam de atenção".
    return t(
      !urgente.value
        ? 'CANAIS_DE_ATENDIMENTO.HEROI.PRECISAM_ATENCAO'
        : 'CANAIS_DE_ATENDIMENTO.HEROI.PRECISAM',
      { count: precisam },
      precisam
    );
  if (consertando)
    return t(
      'CANAIS_DE_ATENDIMENTO.HEROI.CONSERTANDO',
      { count: consertando },
      consertando
    );
  return t(
    'CANAIS_DE_ATENDIMENTO.HEROI.TUDO_CERTO',
    { count: recebendo },
    recebendo
  );
});

const termo = ref('');
const mostraBusca = computed(() => lista.value.length >= MINIMO_PARA_BUSCAR);
const filtrada = computed(() => {
  const procura = normalizar(termo.value);
  if (!mostraBusca.value || !procura) return cartoes.value;
  const soDigitos = [...procura].filter(c => c >= '0' && c <= '9').join('');
  return cartoes.value.filter(({ caixa }) => {
    const { nome, endereco } = nomeEEndereco(caixa);
    const texto = normalizar(`${nome} ${caixa.name} ${endereco}`);
    if (texto.includes(procura)) return true;
    const digitos = [...`${endereco}${caixa.name}`]
      .filter(c => c >= '0' && c <= '9')
      .join('');
    return soDigitos.length >= 3 && digitos.includes(soDigitos);
  });
});
const semResultado = computed(
  () => mostraBusca.value && termo.value.trim() && !filtrada.value.length
);

const adicionar = () => router.push({ name: 'settings_inbox_new' });
// Conta sem canal: direto ao WhatsApp do celular (QR Code), sem a escolha entre oito tipos.
const conectarWhatsapp = () =>
  router.push({
    name: 'settings_inboxes_page_channel',
    params: { sub_page: 'whatsapp_api' },
  });

const apagarRef = ref(null);
const pedirApagar = (caixa, conserto) =>
  apagarRef.value?.abrir(caixa, conserto);
</script>

<template>
  <div
    class="flex flex-col w-full max-w-6xl gap-8 px-0 py-8 mx-auto sm:px-5 md:px-8 md:py-10"
    data-canais
  >
    <!-- Carregando: o topo e os cartões em esqueleto, no lugar onde vão aparecer. -->
    <div
      v-if="carregando"
      data-carregando
      aria-busy="true"
      class="flex flex-col gap-8"
    >
      <span class="sr-only">{{ $t('CANAIS_DE_ATENDIMENTO.CARREGANDO') }}</span>
      <div
        class="flex flex-col gap-4 p-8 h-56 rounded-3xl bg-n-heroi dark:bg-n-heroi-escuro"
      >
        <span class="w-40 h-4 rounded bg-white/10 motion-safe:animate-pulse" />
        <span class="w-2/3 h-8 rounded bg-white/10 motion-safe:animate-pulse" />
        <span class="w-1/2 h-4 rounded bg-white/10 motion-safe:animate-pulse" />
      </div>
      <ul
        class="grid grid-cols-1 gap-4 p-0 m-0 list-none sm:grid-cols-2 lg:grid-cols-3"
      >
        <li
          v-for="n in CARTOES_DO_ESQUELETO"
          :key="n"
          class="flex flex-col gap-4 p-5 shadow-sm min-h-40 rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak"
        >
          <div class="flex gap-3">
            <span
              class="rounded-xl size-12 bg-n-slate-3 motion-safe:animate-pulse"
            />
            <span class="flex flex-col flex-1 gap-2 pt-1">
              <span
                class="w-2/3 h-3 rounded bg-n-slate-3 motion-safe:animate-pulse"
              />
              <span
                class="w-1/2 h-3 rounded bg-n-slate-3 motion-safe:animate-pulse"
              />
            </span>
          </div>
          <span
            class="w-24 h-5 mt-auto rounded-full bg-n-slate-3 motion-safe:animate-pulse"
          />
        </li>
      </ul>
    </div>

    <!-- Não deu para carregar: o topo da casa, calmo, sem parecer lista vazia, com o caminho. -->
    <CanaisHeroi
      v-else-if="erroDeCarga"
      data-erro-de-carga
      :frase="$t('CANAIS_DE_ATENDIMENTO.ERRO_DE_CARGA.TITULO')"
    >
      <!-- #3832: sem "Adicionar canal" aqui. Com a lista sem carregar, o único caminho é carregar de novo. -->
      <template #apoio>
        <p role="alert">
          {{ $t('CANAIS_DE_ATENDIMENTO.ERRO_DE_CARGA.TEXTO') }}
          <template v-if="falhas > 1">
            {{ $t('CANAIS_DE_ATENDIMENTO.ERRO_DE_CARGA.AJUDA') }}
          </template>
        </p>
      </template>
      <template #destaque>
        <div>
          <button
            type="button"
            data-carregar-de-novo
            class="inline-flex items-center gap-2 px-5 text-base font-semibold transition bg-white min-h-12 rounded-xl text-n-heroi hover:bg-white/90 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white"
            @click="carregar"
          >
            <span class="i-lucide-rotate-ccw size-5" aria-hidden="true" />
            {{ $t('CANAIS_DE_ATENDIMENTO.ERRO_DE_CARGA.BOTAO') }}
          </button>
          <!-- #3731: falhou de novo, o caminho até a equipe fica aqui mesmo, com o pedido já escrito. -->
          <PedirAjudaAEquipe
            v-if="falhas > 1"
            class="mt-3"
            motivo="LISTA_NAO_CARREGA"
            prefixo="CANAIS_DE_ATENDIMENTO.AJUDA_DO_CANAL"
            :linhas="[]"
            discreto
            no-escuro
          />
        </div>
      </template>
    </CanaisHeroi>

    <!-- Sem canais: o topo convida a conectar o WhatsApp. -->
    <CanaisHeroi
      v-else-if="!temCanais"
      data-vazio
      :frase="
        podeMexer
          ? $t('CANAIS_DE_ATENDIMENTO.HEROI.VAZIO_TITULO')
          : $t('CANAIS_DE_ATENDIMENTO.HEROI.VAZIO_SEM_PERMISSAO')
      "
    >
      <template #apoio>
        <p class="m-0">
          {{
            podeMexer
              ? $t('CANAIS_DE_ATENDIMENTO.VAZIO.TEXTO')
              : $t('CANAIS_DE_ATENDIMENTO.VAZIO.SEM_PERMISSAO')
          }}
        </p>
      </template>
      <template v-if="podeMexer" #destaque>
        <div
          class="flex flex-col gap-3 sm:flex-row sm:flex-wrap sm:items-center"
        >
          <button
            type="button"
            data-ligar-whatsapp
            data-guia="channels-add"
            class="inline-flex items-center justify-center w-full gap-2 px-5 text-base font-semibold transition bg-white sm:w-auto whitespace-nowrap min-h-12 rounded-xl text-n-heroi hover:bg-white/90 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white"
            @click="conectarWhatsapp"
          >
            <LogoDoCanal
              :caixa="{ channel_type: 'Channel::Whatsapp' }"
              no-escuro
              class="!size-8 !rounded-lg"
            />
            {{ $t('CANAIS_DE_ATENDIMENTO.VAZIO.BOTAO') }}
          </button>
          <button
            type="button"
            data-outro-canal
            class="w-full px-5 text-base font-medium transition sm:w-auto whitespace-nowrap min-h-12 rounded-xl bg-white/10 text-white/90 ring-1 ring-inset ring-white/20 hover:bg-white/20 focus-visible:outline focus-visible:outline-2 focus-visible:outline-white"
            @click="adicionar"
          >
            {{ $t('CANAIS_DE_ATENDIMENTO.VAZIO.OUTRO_CANAL') }}
          </button>
        </div>
      </template>
    </CanaisHeroi>

    <template v-else>
      <CanaisHeroi :frase="fraseDoTopo" data-resumo>
        <template #apoio>
          <p
            v-if="contagem.consertando && contagem.precisam"
            class="m-0"
            data-resumo-consertando
          >
            {{
              $t(
                'CANAIS_DE_ATENDIMENTO.RESUMO.CONSERTANDO',
                { count: contagem.consertando },
                contagem.consertando
              )
            }}
          </p>
          <p
            v-if="contagem.precisam && contagem.recebendo"
            class="m-0"
            data-resumo-recebendo
          >
            {{
              $t(
                'CANAIS_DE_ATENDIMENTO.HEROI.OUTROS_RECEBENDO',
                { count: contagem.recebendo },
                contagem.recebendo
              )
            }}
          </p>
          <p v-if="contagem.consertando && !contagem.precisam" class="m-0">
            {{
              $t(
                'CANAIS_DE_ATENDIMENTO.HEROI.NADA_A_FAZER',
                { count: contagem.consertando },
                contagem.consertando
              )
            }}
          </p>
          <p v-else-if="!contagem.precisam" class="m-0">
            {{ $t('CANAIS_DE_ATENDIMENTO.HEROI.TUDO_CERTO_APOIO') }}
          </p>
          <p
            v-if="contagem.precisam && naoResolveNada"
            class="m-0 text-white"
            data-sem-permissao-geral
          >
            {{
              quemResolveNaConta
                ? $t('CANAIS_DE_ATENDIMENTO.RESUMO.SEM_PERMISSAO_COM_NOME', {
                    nomes: quemResolveNaConta,
                  })
                : $t('CANAIS_DE_ATENDIMENTO.RESUMO.SEM_PERMISSAO')
            }}
          </p>
        </template>
        <template v-if="podeMexer" #acao>
          <button
            type="button"
            data-adicionar
            data-guia="channels-add"
            class="inline-flex items-center gap-2 px-5 text-base font-semibold transition min-h-12 rounded-xl focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white"
            :class="
              urgente
                ? 'bg-white/10 text-white/90 ring-1 ring-inset ring-white/20 hover:bg-white/20'
                : 'bg-white text-n-heroi hover:bg-white/90'
            "
            @click="adicionar"
          >
            <span class="i-lucide-plus size-5" aria-hidden="true" />
            {{ $t('CANAIS_DE_ATENDIMENTO.ADICIONAR') }}
          </button>
        </template>
        <template v-if="urgente" #destaque>
          <ComecePorAqui
            :caixa="urgente.caixa"
            :estado="urgente.estado"
            :pode-conectar="podeConectar"
            :pode-entrar="podeEntrarPorIntegracao"
            :agora="agora"
          />
        </template>
      </CanaisHeroi>

      <!-- A lista na tela é a da última carga: avisa que pode estar desatualizada e dá o caminho. -->
      <div
        v-if="falhou"
        data-lista-velha
        class="flex flex-wrap items-center gap-3 px-4 py-2 -mt-4 rounded-xl bg-n-amber-3 text-n-amber-12"
      >
        <span class="i-lucide-cloud-off size-5 shrink-0" aria-hidden="true" />
        <p class="flex-1 mb-0 text-sm min-w-48" role="alert">
          {{ $t('CANAIS_DE_ATENDIMENTO.ERRO_DE_CARGA.LISTA_VELHA') }}
        </p>
        <Button
          data-carregar-de-novo
          icon="i-lucide-rotate-ccw"
          :label="$t('CANAIS_DE_ATENDIMENTO.ERRO_DE_CARGA.BOTAO')"
          size="sm"
          variant="faded"
          color="amber"
          class="min-h-11"
          @click="carregar"
        />
      </div>

      <AvisoDaJornada
        v-if="canalSumiu"
        data-canal-sumiu
        tom="azul"
        icone="i-lucide-info"
        :titulo="$t('CANAIS_DE_ATENDIMENTO.CANAL_SUMIU.TITULO')"
        :texto="$t('CANAIS_DE_ATENDIMENTO.CANAL_SUMIU.TEXTO')"
      />
      <div v-if="soVer" class="relative">
        <AvisoDaJornada
          data-so-ver
          tom="azul"
          icone="i-lucide-lock"
          class="pe-14"
          :titulo="$t('CANAIS_DE_ATENDIMENTO.SO_VER_ADICIONAR.TITULO')"
          :texto="
            quemResolveNaConta
              ? $t('CANAIS_DE_ATENDIMENTO.SO_VER_ADICIONAR.TEXTO', {
                  nomes: quemResolveNaConta,
                })
              : $t('CANAIS_DE_ATENDIMENTO.SO_VER_ADICIONAR.TEXTO_SEM_NOMES')
          "
        />
        <button
          type="button"
          data-fechar-so-ver
          class="absolute grid rounded-lg top-2 end-2 place-items-center size-11 text-n-slate-11 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          :aria-label="$t('CANAIS_DE_ATENDIMENTO.SO_VER_ADICIONAR.FECHAR')"
          @click="soVer = false"
        >
          <span class="i-lucide-x size-5" aria-hidden="true" />
        </button>
      </div>

      <section
        data-seus-canais
        aria-labelledby="canais-seus"
        class="flex flex-col gap-5"
      >
        <div class="flex flex-wrap items-end justify-between gap-4">
          <h2
            id="canais-seus"
            class="m-0 text-2xl font-semibold tracking-tight text-n-slate-12"
          >
            {{ $t('CANAIS_DE_ATENDIMENTO.SEUS_CANAIS') }}
            <span class="font-normal text-n-slate-10" data-contagem>{{
              termo.trim() && mostraBusca
                ? $t('CANAIS_DE_ATENDIMENTO.BUSCA.CONTAGEM', {
                    achados: filtrada.length,
                    total: lista.length,
                  })
                : lista.length
            }}</span>
          </h2>
          <label v-if="mostraBusca" class="relative w-full sm:w-80" data-busca>
            <span class="sr-only">
              {{ $t('CANAIS_DE_ATENDIMENTO.BUSCA.ROTULO') }}
            </span>
            <span
              class="absolute -translate-y-1/2 i-lucide-search size-4 start-3 top-1/2 text-n-slate-10"
              aria-hidden="true"
            />
            <input
              v-model="termo"
              type="search"
              :placeholder="$t('CANAIS_DE_ATENDIMENTO.BUSCA.PLACEHOLDER')"
              class="w-full !mb-0 text-sm border rounded-xl min-h-11 !ps-9 pe-3 [&::-webkit-search-cancel-button]:hidden border-n-weak bg-n-solid-1 text-n-slate-12 placeholder:text-n-slate-10 focus:outline-n-brand"
            />
          </label>
        </div>

        <div
          v-if="semResultado"
          data-sem-resultado
          class="flex flex-col items-center gap-3 px-6 py-10 text-center border rounded-2xl border-n-weak bg-n-solid-1"
        >
          <p class="mb-0 text-base text-n-slate-12">
            {{
              $t('CANAIS_DE_ATENDIMENTO.BUSCA.NADA', { termo: termo.trim() })
            }}
          </p>
          <Button
            data-limpar-busca
            variant="faded"
            color="slate"
            :label="$t('CANAIS_DE_ATENDIMENTO.BUSCA.LIMPAR')"
            class="min-h-11"
            @click="termo = ''"
          />
        </div>

        <ul
          v-else
          class="grid grid-cols-1 gap-4 p-0 m-0 list-none sm:grid-cols-2 lg:grid-cols-3"
        >
          <CartaoDoCanal
            v-for="item in filtrada"
            :key="item.caixa.id"
            :caixa="item.caixa"
            :estado="item.estado"
            :pode-apagar="podeMexer"
            :pode-conectar="podeConectar"
            :pode-entrar="podeEntrarPorIntegracao"
            :aviso-no-cartao="!naoResolveNada"
            :quem-resolve="quemResolveNaConta"
            :em-destaque="urgente?.caixa.id === item.caixa.id"
            :agora="agora"
            @apagar="pedirApagar"
          />
        </ul>
      </section>
    </template>

    <ApagarCanalDialog ref="apagarRef" />
  </div>
</template>
