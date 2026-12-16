<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAdmin } from 'dashboard/composables/useAdmin';
import ContratadosAPI from 'dashboard/api/autonomia/contratados';
import AgentesHeroi from '../components/AgentesHeroi.vue';
import AgenteBotao from '../components/AgenteBotao.vue';
import AgenteErro from '../components/AgenteErro.vue';
import AgenteGaveta from '../components/AgenteGaveta.vue';
import CelularConversa from '../components/CelularConversa.vue';
import DadosDaCorretoraForm from '../components/DadosDaCorretoraForm.vue';
import { MODELOS_CONTRATADOS, descritorDe } from '../constants/contratados';
import { erroDoContratado } from '../utils/contratado';
import {
  iconeDoPreco,
  linhaDoPreco,
  notaAntesDeCriar,
  testeGratis,
} from '../utils/planoDoContratado';
import { GAVETA } from '../utils/pagina';

// #3211 (Tarefa 27) — a página de um agente pronto que a corretora contrata (rota autonomia_contratado_modelo;
// mockup aprovado, estados 02 a 04): o que ele faz, o que vai pedir e uma conversa de exemplo. "Contratar" abre o
// passo 1, os dados da corretora (DadosDaCorretoraForm). O servidor cria o agente em rascunho ("Falta terminar") e a
// tela segue para a página dele com a gaveta do contratado aberta (`?gaveta=contratado`, passo 2: o acesso). A
// recusa (422) volta para o formulário, com o campo que o servidor apontou. Depois de criado, o botão continua
// ocupado até a navegação: um segundo clique criaria outro agente.
// A conta sem a chave de IA própria (`falta_chave_de_ia` da lista) vê o aviso antes de "Contratar", que fica
// desabilitado: o servidor recusaria (`sem_chave_de_ia`). Quem administra ganha o botão para Integrações.
// #3270: a mesma leitura traz o preço e o período grátis do modelo (`planos`), na linha logo abaixo do texto do herói.
// Enquanto lê, uma linha de esqueleto no lugar do preço. Se a leitura falha, ou volta sem o plano deste modelo, a linha
// diz que o preço não apareceu e "Contratar" fica desabilitado, como sem a chave de IA: ninguém contrata sem ver quanto
// vai pagar.
// #3273: os textos do modelo (`MODELO.*`) vêm do prefixo do descritor dele, com os mesmos sufixos para todo modelo. Só o
// "Voltar" fica fixo, porque aparece também para o modelo que a tela não conhece (sem descritor).
// #3947: com dias grátis pela frente, "Contratar" vira "Testar grátis por 7 dias" (os dias vêm do plano), e o formulário
// diz "Começar o teste". Quem já começou os dias vê os que faltam e "Criar o agente". Sem eles, segue "Contratar". A
// linha acima do botão do formulário diz que nada é cobrado sem o OK. Enquanto o preço carrega, o botão espera, para não
// trocar de texto na frente da pessoa; se o preço falha, ele vira "Tentar de novo".
const props = defineProps({
  modelo: { type: String, required: true },
});

const { t, locale } = useI18n();
const router = useRouter();
const { isAdmin } = useAdmin();

const conhecido = computed(() => MODELOS_CONTRATADOS.includes(props.modelo));
const prefixo = computed(() => descritorDe(props.modelo)?.prefixo);
const tModelo = (chave, ...valores) =>
  t(`${prefixo.value}.MODELO.${chave}`, ...valores);
const aberto = ref(false);
const enviando = ref(false);
const erro = ref(null);
const formulario = ref(null);
const faltaChaveDeIa = ref(false);
const plano = ref(null);
const LEITURA = { LENDO: 'lendo', PRONTA: 'pronta', FALHOU: 'falhou' };
const leitura = ref(LEITURA.LENDO);
const falhas = ref(0);
// O servidor respondeu sem este modelo na lista: a conta não o tem, e ler de novo não muda nada.
const naoLiberado = ref(false);

const ler = async () => {
  leitura.value = LEITURA.LENDO;
  try {
    const { data } = await ContratadosAPI.lista();
    faltaChaveDeIa.value = data?.falta_chave_de_ia === true;
    naoLiberado.value =
      Array.isArray(data?.modelos) && !data.modelos.includes(props.modelo);
    plano.value = data?.planos?.[props.modelo] || null;
    leitura.value = plano.value ? LEITURA.PRONTA : LEITURA.FALHOU;
  } catch {
    leitura.value = LEITURA.FALHOU;
  }
  if (leitura.value === LEITURA.FALHOU) falhas.value += 1;
};

onMounted(ler);

const preco = computed(() => linhaDoPreco(t, plano.value, locale.value));
const iconePreco = computed(() => iconeDoPreco(plano.value));
const lendo = computed(() => leitura.value === LEITURA.LENDO);
const precoFalhou = computed(() => leitura.value === LEITURA.FALHOU);

const avisoDoPreco = computed(() =>
  falhas.value > 1
    ? t('AGENTS.CONTRATADOS.PLANO.PRECO_FALHOU_DE_NOVO')
    : t('AGENTS.CONTRATADOS.PLANO.PRECO_FALHOU')
);

const teste = computed(() => testeGratis(plano.value));
const nota = computed(() => notaAntesDeCriar(t, plano.value));
const rotuloDoBotao = computed(() => {
  if (precoFalhou.value) return t('AGENTS.CONTRATADOS.PLANO.TENTAR');
  if (!teste.value) return tModelo('CONTRATAR');
  const { comecou, dias } = teste.value;
  if (!comecou) return t('AGENTS.CONTRATADOS.TESTAR.BOTAO', { dias }, dias);
  return dias === 0
    ? t('AGENTS.CONTRATADOS.TESTAR.BOTAO_ULTIMO_DIA')
    : t('AGENTS.CONTRATADOS.TESTAR.BOTAO_JA_COMECOU', { dias }, dias);
});
const textos = computed(() => {
  if (!teste.value) {
    return {
      titulo: t('AGENTS.CONTRATADOS.CONTRATAR.TITULO'),
      enviar: t('AGENTS.CONTRATADOS.CONTRATAR.ENVIAR'),
      enviando: t('AGENTS.CONTRATADOS.CONTRATAR.ENVIANDO'),
    };
  }
  if (teste.value.comecou) {
    return {
      titulo: t('AGENTS.CONTRATADOS.TESTAR.CRIAR'),
      enviar: t('AGENTS.CONTRATADOS.TESTAR.CRIAR'),
      enviando: t('AGENTS.CONTRATADOS.TESTAR.CRIANDO'),
    };
  }
  return {
    titulo: t('AGENTS.CONTRATADOS.TESTAR.TITULO'),
    enviar: t('AGENTS.CONTRATADOS.TESTAR.ENVIAR'),
    enviando: t('AGENTS.CONTRATADOS.TESTAR.ENVIANDO'),
  };
});

// A conta vem da rota atual (o roteador repete o `accountId` na rota pelo nome).
const abrirIntegracoes = () => router.push({ name: 'settings_applications' });

const itensFaz = computed(() => [
  tModelo('FAZ.DUVIDAS'),
  tModelo('FAZ.COTA'),
  tModelo('FAZ.ESCOLHE'),
  tModelo('FAZ.PROPOSTA'),
]);

const itensPrecisa = computed(() => [
  { texto: tModelo('PRECISA.DADOS') },
  {
    texto: tModelo('PRECISA.LOGIN'),
    detalhe: tModelo('PRECISA.LOGIN_DETALHE'),
  },
  { texto: tModelo('PRECISA.CANAL') },
]);

// A conversa de exemplo usa um agente e uma corretora inventados (o nome de verdade é cada corretora que dá).
const nomeDoExemplo = computed(() => tModelo('EXEMPLO_NOME'));
const corretoraDoExemplo = computed(() => tModelo('EXEMPLO_CORRETORA'));
const conversa = computed(() => {
  const doExemplo = {
    nome: nomeDoExemplo.value,
    corretora: corretoraDoExemplo.value,
  };
  return [
    {
      de: 'cliente',
      texto: tModelo('CONVERSA.CLIENTE_1'),
      hora: '19:20',
    },
    {
      de: 'agente',
      texto: tModelo('CONVERSA.AGENTE_1', doExemplo),
      hora: '19:20',
    },
    {
      de: 'cliente',
      texto: tModelo('CONVERSA.CLIENTE_2'),
      hora: '19:21',
    },
    {
      de: 'agente',
      texto: tModelo('CONVERSA.AGENTE_2'),
      hora: '19:21',
    },
    {
      de: 'cliente',
      texto: tModelo('CONVERSA.CLIENTE_3'),
      hora: '19:22',
    },
    {
      de: 'agente',
      texto: tModelo('CONVERSA.AGENTE_3'),
      hora: '19:22',
    },
    {
      de: 'cliente',
      texto: tModelo('CONVERSA.CLIENTE_4'),
      hora: '19:24',
    },
    {
      de: 'agente',
      texto: tModelo('CONVERSA.AGENTE_4'),
      hora: '19:25',
    },
  ];
});

const voltar = () => router.push({ name: 'autonomia_agents_builder' });

const abrir = () => {
  if (faltaChaveDeIa.value || lendo.value) return;
  erro.value = null;
  aberto.value = true;
};

// Sem o preço ninguém contrata às cegas: o botão lê de novo.
const tocar = () => (precoFalhou.value ? ler() : abrir());

// Esc e o clique fora não fecham com o que a pessoa escreveu (o X continua fechando), nem enquanto contrata.
const podeFechar = () => !enviando.value && !formulario.value?.temMudanca();

const fechar = () => {
  if (enviando.value) return;
  aberto.value = false;
};

const contratar = async campos => {
  if (enviando.value) return;
  enviando.value = true;
  erro.value = null;
  let agente;
  try {
    ({ data: agente } = await ContratadosAPI.contratar(props.modelo, campos));
  } catch (falha) {
    erro.value = erroDoContratado(t, falha);
    enviando.value = false;
    return;
  }
  router.push({
    name: 'autonomia_agent_panel',
    params: { agentId: agente.id },
    query: { gaveta: GAVETA.CONTRATADO },
  });
};
</script>

<template>
  <div class="w-full h-full overflow-y-auto bg-n-background">
    <div
      :data-modelo="modelo"
      class="flex flex-col w-full max-w-5xl gap-8 px-4 py-6 mx-auto md:px-6"
    >
      <button
        type="button"
        data-voltar
        class="inline-flex items-center gap-1 text-sm font-semibold min-h-11 w-fit text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="voltar"
      >
        <span
          class="i-lucide-arrow-left size-4 rtl:rotate-180"
          aria-hidden="true"
        />
        {{ t('AGENTS.CONTRATADOS.MODELO.VOLTAR') }}
      </button>

      <AgenteErro
        v-if="!conhecido || naoLiberado"
        data-modelo-desconhecido
        tom="ambar"
        :titulo="t('AGENTS.CONTRATADOS.ERRO.INDISPONIVEL')"
      />

      <template v-else>
        <AgenteErro
          v-if="faltaChaveDeIa"
          data-falta-chave-de-ia
          tom="ambar"
          :titulo="tModelo('SEM_CHAVE_DE_IA.TITULO')"
          :garantia="
            isAdmin
              ? tModelo('SEM_CHAVE_DE_IA.TEXTO')
              : tModelo('SEM_CHAVE_DE_IA.TEXTO_SEM_ADMIN')
          "
          :acao="isAdmin ? tModelo('SEM_CHAVE_DE_IA.ACAO') : ''"
          icone-acao="i-lucide-arrow-right"
          @acao="abrirIntegracoes"
        />
        <AgentesHeroi :titulo="tModelo('TITULO')" :texto="tModelo('TEXTO')">
          <template #detalhe>
            <span
              v-if="lendo"
              data-preco-carregando
              role="status"
              class="relative block w-64 h-6 max-w-full rounded-lg bg-white/20 motion-safe:animate-pulse"
            >
              <span class="sr-only">
                {{ t('AGENTS.CONTRATADOS.PLANO.PRECO_CARREGANDO') }}
              </span>
            </span>
            <p
              v-else-if="precoFalhou"
              data-preco-falhou
              role="alert"
              class="flex items-start gap-2 m-0 text-base font-semibold text-white text-balance"
            >
              <span
                class="i-lucide-circle-alert size-5 mt-0.5 shrink-0"
                aria-hidden="true"
              />
              {{ avisoDoPreco }}
            </p>
            <p
              v-else
              data-preco
              class="flex items-start gap-2 m-0 text-base font-semibold text-white text-balance"
            >
              <span
                class="size-5 mt-0.5 shrink-0"
                :class="iconePreco"
                aria-hidden="true"
              />
              {{ preco }}
            </p>
          </template>
          <template #acoes>
            <AgenteBotao
              data-contratar
              variante="branco"
              tamanho="xl"
              class="w-full md:w-auto"
              :desabilitado="faltaChaveDeIa"
              :carregando="lendo"
              :rotulo-carregando="t('AGENTS.CONTRATADOS.PLANO.AGUARDE')"
              @click="tocar"
            >
              {{ rotuloDoBotao }}
            </AgenteBotao>
          </template>
        </AgentesHeroi>

        <div class="grid grid-cols-1 gap-6 lg:grid-cols-[minmax(0,1fr)_24rem]">
          <div class="flex flex-col gap-6">
            <section
              class="flex flex-col gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak md:p-6"
            >
              <h2 class="m-0 text-lg font-semibold text-n-slate-12">
                {{ tModelo('FAZ_TITULO') }}
              </h2>
              <ul class="flex flex-col gap-3 p-0 m-0 list-none">
                <li
                  v-for="item in itensFaz"
                  :key="item"
                  class="flex items-start gap-3 text-base text-n-slate-12"
                >
                  <span
                    class="i-lucide-circle-check mt-0.5 size-5 shrink-0 text-n-teal-11"
                    aria-hidden="true"
                  />
                  {{ item }}
                </li>
              </ul>
            </section>
            <section
              class="flex flex-col gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak md:p-6"
            >
              <h2 class="m-0 text-lg font-semibold text-n-slate-12">
                {{ tModelo('PRECISA_TITULO') }}
              </h2>
              <ol class="flex flex-col gap-3 p-0 m-0 list-none">
                <li
                  v-for="(item, indice) in itensPrecisa"
                  :key="item.texto"
                  class="flex items-start gap-3 text-base text-n-slate-12"
                >
                  <span
                    aria-hidden="true"
                    class="grid text-sm font-semibold rounded-full place-items-center size-6 shrink-0 bg-n-blue-3 text-n-blue-11"
                  >
                    {{ indice + 1 }}
                  </span>
                  <span class="flex flex-col gap-0.5">
                    {{ item.texto }}
                    <span v-if="item.detalhe" class="text-sm text-n-slate-11">
                      {{ item.detalhe }}
                    </span>
                  </span>
                </li>
              </ol>
              <p
                class="flex items-start gap-2 p-3 m-0 text-sm rounded-xl bg-n-slate-2 text-n-slate-12"
              >
                <span
                  class="i-lucide-sparkles mt-0.5 size-4 shrink-0 text-n-slate-11"
                  aria-hidden="true"
                />
                {{ tModelo('PRONTO') }}
              </p>
            </section>
          </div>
          <section class="flex flex-col gap-3">
            <h2 class="m-0 text-lg font-semibold text-n-slate-12">
              {{ tModelo('EXEMPLO_TITULO') }}
            </h2>
            <CelularConversa
              :mensagens="conversa"
              :nome="nomeDoExemplo"
              :estado="corretoraDoExemplo"
              :rotulo-sr="tModelo('EXEMPLO_SR')"
            />
          </section>
        </div>
        <div class="flex flex-col gap-3 md:hidden">
          <p
            v-if="!lendo"
            data-preco-celular
            class="m-0 text-base font-semibold text-center text-balance text-n-slate-12"
          >
            {{ precoFalhou ? avisoDoPreco : preco }}
          </p>
          <AgenteBotao
            data-contratar-celular
            tamanho="xl"
            bloco
            :desabilitado="faltaChaveDeIa"
            :carregando="lendo"
            :rotulo-carregando="t('AGENTS.CONTRATADOS.PLANO.AGUARDE')"
            @click="tocar"
          >
            {{ rotuloDoBotao }}
          </AgenteBotao>
        </div>
      </template>
    </div>

    <AgenteGaveta
      v-if="aberto"
      :titulo="textos.titulo"
      :pode-fechar="podeFechar"
      @fechar="fechar"
    >
      <DadosDaCorretoraForm
        ref="formulario"
        modo="contratar"
        :acao="textos.enviar"
        :ocupado="enviando"
        :erro="erro"
        @enviar="contratar"
      />
      <template #rodape>
        <p
          v-if="nota"
          data-nota-antes-de-criar
          class="m-0 text-sm text-n-slate-12"
        >
          {{ nota }}
        </p>
        <AgenteBotao
          data-contratar-enviar
          tamanho="xl"
          bloco
          :carregando="enviando"
          :rotulo-carregando="textos.enviando"
          @click="formulario?.enviar()"
        >
          {{ textos.enviar }}
        </AgenteBotao>
      </template>
    </AgenteGaveta>
  </div>
</template>
