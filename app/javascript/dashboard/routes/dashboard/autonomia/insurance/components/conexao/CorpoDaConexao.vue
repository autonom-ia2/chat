<script setup>
import { computed, onMounted, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useCanManage } from 'dashboard/composables/useCanManage';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import CampoErro from '../../../agentes/components/CampoErro.vue';
import { CLASSE_DO_CAMPO, anelDoCampo } from '../../../agentes/utils/campo';
import InsuranceConnectionsTab from '../InsuranceConnectionsTab.vue';
import { CONNECTION_STATES } from '../../insuranceContract';
import { useConexaoDaCotacao } from './useConexaoDaCotacao';
import { quando } from './quando';

// #3703 PR 1 — o corpo da aba Conexão com o Aggilizador no desenho novo, no caminho feliz: a primeira vez (o acesso
// e o que acontece depois), conectando (as etapas, que mudam sozinhas) e pronta (o que a corretora tem no Aggilizador
// e a conexão). O PR 4 trouxe os alertas da pronta: seguradora recusando o acesso, produto sem seguradora e nenhum
// produto. Os outros estados ganham tela nos PRs 2 a 5 da #3703; até lá, a aba antiga os mostra aqui dentro,
// para nada ficar sem caminho com a flag ligada numa conta de teste.
const { t, te } = useI18n();
const route = useRoute();
const router = useRouter();
// A saída de socorro é um botão de 44 px, não um link pequeno (o PR 3 troca pelo "Pedir ajuda" do Canais).
const pedirAjuda = () =>
  router.push({
    name: 'central_de_ajuda',
    params: { accountId: route.params.accountId },
  });
const NS = 'INSURANCE.CONEXAO_NOVA';
const canManage = useCanManage('insurance_manage');
const base = `conexao-${useId()}`;

const {
  conexao,
  agente,
  status,
  produtos,
  produtosDoAgente,
  agenteCota,
  conferindo,
  situacaoDoAgente,
  temAgente,
  importa,
  recusadas,
  semSeguradora,
  semProduto,
  produtosLidos,
  enviando,
  erroAoConectar,
  conferirFalhou,
  telaPara,
  carregar,
  conectar,
  conferirAgora,
  trocar,
  retomar,
} = useConexaoDaCotacao();

onMounted(carregar);

const tela = computed(() => telaPara(canManage.value));
// Saiu da aba antiga (o problema se resolveu lá): a tela nova volta a acompanhar a conexão.
watch(tela, (agora, antes) => {
  if (antes === 'antiga' && agora !== 'antiga') retomar();
});
const nome = computed(
  () => agente.value?.name?.trim() || t('INSURANCE.AGENTE_NOVO.SEM_NOME')
);
const cotando = computed(() => situacaoDoAgente.value === 'cotando');

// ---- Primeira vez: o acesso do Aggilizador ----
const usuario = ref('');
const senha = ref('');
const mostrarSenha = ref(false);
// Os campos que estavam vazios no último envio; saem quando a pessoa escreve neles.
const faltando = ref([]);
// Quantas vezes seguidas o envio não voltou: na segunda, a tela oferece o suporte.
const enviosFalhos = ref(0);

const mexeu = campo => {
  faltando.value = faltando.value.filter(c => c !== campo);
};

const enviar = async () => {
  const username = usuario.value.trim();
  const password = senha.value;
  faltando.value = [!username && 'usuario', !password && 'senha'].filter(
    Boolean
  );
  if (faltando.value.length) return;
  const foi = await conectar({ username, password });
  if (foi) {
    // A senha só existe no campo enquanto a pessoa digita.
    senha.value = '';
    enviosFalhos.value = 0;
  } else {
    enviosFalhos.value += 1;
  }
};

const DEPOIS = ['ENTRAR', 'LER', 'PRONTO'];

// ---- Conectando: as etapas ----
// preparando: o 1º passo é "Preparando a conexão"; o "Entramos" só depois do login.
const etapas = computed(() => {
  const s = status.value;
  const entrou = s === CONNECTION_STATES.DISCOVERING;
  const primeira = entrou
    ? {
        chave: 'entrou',
        estado: 'feito',
        titulo: t(`${NS}.CONECTANDO.ENTROU`),
        texto: conexao.value.last_authenticated_at
          ? t(`${NS}.CONECTANDO.ENTROU_QUANDO`, {
              quando: quando(t, conexao.value.last_authenticated_at),
            })
          : '',
      }
    : {
        chave: s === CONNECTION_STATES.PROVISIONING ? 'preparando' : 'entrando',
        estado: 'agora',
        titulo:
          s === CONNECTION_STATES.PROVISIONING
            ? t(`${NS}.CONECTANDO.PREPARANDO`)
            : t(`${NS}.CONECTANDO.ENTRANDO`),
        texto: t(`${NS}.CONECTANDO.SEGUNDOS`),
      };
  return [
    primeira,
    {
      chave: 'lendo',
      estado: entrou ? 'agora' : 'depois',
      titulo: t(`${NS}.CONECTANDO.LENDO`),
      texto: t(`${NS}.CONECTANDO.LENDO_TEXTO`),
    },
    {
      chave: 'pronto',
      estado: 'depois',
      titulo: t(`${NS}.CONECTANDO.PRONTO`),
      texto: t(`${NS}.CONECTANDO.PRONTO_TEXTO`),
    },
  ];
});

// ---- Pronta: os produtos e a conexão ----
// O nome do produto como o Aggilizador escreve; conexão gravada antes do `label` cai na tradução, e por último no
// "Ramo N" (o mesmo da aba antiga: um código nosso nunca aparece cru na tela).
const rotulo = produto => {
  if (produto.label) return produto.label;
  const chave = `INSURANCE.PRODUCTS.${produto.product.toUpperCase()}`;
  if (te(chave)) return t(chave);
  return produto.product.startsWith('ramo_')
    ? t('INSURANCE.CAPABILITIES.UNNAMED_BRANCH', {
        ramo: produto.product.slice(5),
      })
    : produto.product;
};
// O que o agente cota primeiro; depois, mais seguradoras primeiro.
const produtosEmOrdem = computed(() =>
  [...produtos.value].sort(
    (a, b) =>
      Number(agenteCota(b)) - Number(agenteCota(a)) ||
      b.seguradoras - a.seguradoras
  )
);
const comAgente = temAgente;
// "A", "A e B", "A, B e C".
const emLista = nomes => {
  if (nomes.length < 2) return nomes.join('');
  return t(`${NS}.PRODUTOS.LISTA`, {
    primeiros: nomes.slice(0, -1).join(', '),
    ultimo: nomes[nomes.length - 1],
  });
};
const listaDoAgente = computed(() =>
  emLista(produtosDoAgente.value.map(rotulo))
);

// ---- Pronta com alerta (#3703 PR 4) ----
// O cartão das seguradoras que não aceitam o acesso da corretora: quem, onde arrumar e que o agente segue cotando com
// as outras. Os nomes, quando se sabe todos; senão, a contagem.
const recusa = computed(() => {
  const r = recusadas.value;
  if (!r) return null;
  const todosOsNomes = r.nomes.length === r.n;
  return {
    titulo:
      todosOsNomes && r.n === 1
        ? t(`${NS}.ALERTA.RECUSA.TITULO_UMA`, { seguradora: r.nomes[0] })
        : t(`${NS}.ALERTA.RECUSA.TITULO`, { n: r.n }, r.n),
    // Lista parcial (registro antigo sem todos os nomes) não aparece: pareceria a lista inteira.
    nomes: todosOsNomes && r.n > 1 ? emLista(r.nomes) : '',
    vista: r.em ? quando(t, r.em) : '',
  };
});
// O que cada produto diz, quando importa ao agente: nenhuma seguradora cotando, ou alguma recusando o acesso.
const alertaDo = produto => {
  if (!importa(produto)) return null;
  if (semSeguradora(produto)) return 'sem_seguradora';
  return produto.recusadas.length ? 'recusa' : null;
};
const seloDo = produto => {
  if (semSeguradora(produto)) return t(`${NS}.ALERTA.PRODUTO.SEM_SEGURADORA`);
  return produto.recusadas.length === 1
    ? t(`${NS}.ALERTA.PRODUTO.SEM_UMA`, {
        seguradora: produto.recusadas[0].nome,
      })
    : t(`${NS}.ALERTA.PRODUTO.SEM_VARIAS`, { n: produto.recusadas.length });
};
// "8 seguradoras", ou "10 de 12 seguradoras cotam" quando alguma está fora.
const contagemDo = produto => {
  if (comAgente.value && !agenteCota(produto)) {
    return t(
      `${NS}.PRODUTOS.SEGURADORAS_NO_AGGILIZADOR`,
      { n: produto.seguradoras },
      produto.seguradoras
    );
  }
  if (produto.cotam < produto.seguradoras && produto.cotam > 0) {
    return t(
      `${NS}.ALERTA.PRODUTO.COTAM_DE`,
      { n: produto.cotam, total: produto.seguradoras },
      produto.cotam
    );
  }
  if (semSeguradora(produto)) return t(`${NS}.ALERTA.PRODUTO.NENHUMA_COTA`);
  return t(
    `${NS}.PRODUTOS.SEGURADORAS`,
    { n: produto.seguradoras },
    produto.seguradoras
  );
};
const lidos = computed(() => quando(t, conexao.value.last_capability_scan_at));
const conferidaEm = computed(() =>
  quando(
    t,
    conexao.value.last_healthcheck_at ||
      conexao.value.evidence?.at ||
      conexao.value.last_authenticated_at
  )
);

const CARTAO =
  'flex flex-col gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6';
const CAMPO = CLASSE_DO_CAMPO;
</script>

<template>
  <div v-if="tela === 'carregando'" data-corpo-carregando :class="CARTAO">
    <p class="m-0 text-sm text-n-slate-11">{{ t(`${NS}.CARREGANDO`) }}</p>
    <span
      v-for="largura in ['w-2/3', 'w-1/2', 'w-3/5']"
      :key="largura"
      aria-hidden="true"
      class="block h-3 rounded-full bg-n-alpha-2 animate-pulse"
      :class="largura"
    />
  </div>

  <!-- A leitura falhou: o problema e o passo estão no topo; aqui não há nada a mostrar. -->
  <template v-else-if="tela === 'nao_abriu'" />

  <InsuranceConnectionsTab v-else-if="tela === 'antiga'" @mudou="trocar" />

  <!-- Primeira vez: o acesso e o que acontece depois. -->
  <div
    v-else-if="tela === 'primeira'"
    data-corpo-primeira
    class="grid items-start gap-6 lg:grid-cols-[minmax(0,3fr)_minmax(0,2fr)]"
  >
    <form
      data-form-primeira
      :aria-labelledby="`${base}-titulo`"
      :class="CARTAO"
      novalidate
      @submit.prevent="enviar"
    >
      <div class="flex flex-col gap-1">
        <h2
          :id="`${base}-titulo`"
          class="m-0 text-lg font-semibold text-n-slate-12"
        >
          {{ t(`${NS}.FORM.TITULO`) }}
        </h2>
        <p class="m-0 text-sm text-n-slate-11">{{ t(`${NS}.FORM.TEXTO`) }}</p>
      </div>

      <div
        v-if="erroAoConectar"
        data-erro-ao-conectar
        role="alert"
        class="flex items-start gap-3 p-4 rounded-2xl bg-n-ruby-2 ring-1 ring-inset ring-n-ruby-6"
      >
        <span
          aria-hidden="true"
          class="i-lucide-circle-alert size-5 shrink-0 text-n-ruby-11"
        />
        <div class="flex flex-col gap-1 min-w-0">
          <p class="m-0 text-base font-semibold text-n-slate-12">
            {{ t(`${NS}.FORM.ERRO.TITULO`) }}
          </p>
          <p class="m-0 text-sm text-n-slate-12">
            {{ t(`${NS}.FORM.ERRO.TEXTO`) }}
          </p>
          <div
            v-if="enviosFalhos > 1"
            data-erro-de-novo
            class="flex flex-col items-start gap-2 mt-1"
          >
            <p class="m-0 text-sm text-n-slate-12">
              {{ t(`${NS}.FORM.ERRO.DE_NOVO`) }}
            </p>
            <AgenteBotao
              data-pedir-ajuda
              variante="contorno"
              tamanho="lg"
              @click="pedirAjuda"
            >
              {{ t(`${NS}.NAO_ABRIU.AJUDA`) }}
            </AgenteBotao>
          </div>
        </div>
      </div>

      <div class="grid gap-4 md:grid-cols-2">
        <div class="flex flex-col gap-1">
          <label
            :for="`${base}-usuario`"
            class="text-sm font-medium text-n-slate-12"
          >
            {{ t(`${NS}.FORM.USUARIO`) }}
          </label>
          <input
            :id="`${base}-usuario`"
            v-model="usuario"
            data-campo-usuario
            type="text"
            autocomplete="off"
            autocapitalize="none"
            autocorrect="off"
            spellcheck="false"
            :placeholder="t(`${NS}.FORM.USUARIO_EXEMPLO`)"
            :disabled="enviando"
            :aria-invalid="faltando.includes('usuario') ? 'true' : 'false'"
            :aria-describedby="
              faltando.includes('usuario') ? `${base}-usuario-erro` : undefined
            "
            :class="[CAMPO, anelDoCampo(faltando.includes('usuario'))]"
            @input="mexeu('usuario')"
          />
          <CampoErro
            v-if="faltando.includes('usuario')"
            :id="`${base}-usuario-erro`"
            :texto="t(`${NS}.FORM.FALTA_USUARIO`)"
          />
        </div>
        <div class="flex flex-col gap-1">
          <label
            :for="`${base}-senha`"
            class="text-sm font-medium text-n-slate-12"
          >
            {{ t(`${NS}.FORM.SENHA`) }}
          </label>
          <div class="relative">
            <input
              :id="`${base}-senha`"
              v-model="senha"
              data-campo-senha
              :type="mostrarSenha ? 'text' : 'password'"
              autocomplete="new-password"
              autocapitalize="none"
              autocorrect="off"
              spellcheck="false"
              class="pe-12"
              :disabled="enviando"
              :aria-invalid="faltando.includes('senha') ? 'true' : 'false'"
              :aria-describedby="
                faltando.includes('senha') ? `${base}-senha-erro` : undefined
              "
              :class="[CAMPO, anelDoCampo(faltando.includes('senha'))]"
              @input="mexeu('senha')"
            />
            <button
              type="button"
              data-mostrar-senha
              :aria-label="
                mostrarSenha
                  ? t(`${NS}.FORM.ESCONDER`)
                  : t(`${NS}.FORM.MOSTRAR`)
              "
              :aria-pressed="mostrarSenha ? 'true' : 'false'"
              :aria-controls="`${base}-senha`"
              :disabled="enviando"
              class="absolute inset-y-0 grid p-0 end-0 w-11 place-items-center rounded-e-xl text-n-slate-11 hover:text-n-slate-12 disabled:opacity-60 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
              @click="mostrarSenha = !mostrarSenha"
            >
              <span
                class="size-5"
                :class="mostrarSenha ? 'i-lucide-eye-off' : 'i-lucide-eye'"
                aria-hidden="true"
              />
            </button>
          </div>
          <CampoErro
            v-if="faltando.includes('senha')"
            :id="`${base}-senha-erro`"
            :texto="t(`${NS}.FORM.FALTA_SENHA`)"
          />
        </div>
      </div>

      <div>
        <AgenteBotao
          data-conectar
          type="submit"
          tamanho="lg"
          :carregando="enviando"
          :rotulo-carregando="t(`${NS}.FORM.CONECTANDO`)"
        >
          {{ t(`${NS}.FORM.CONECTAR`) }}
        </AgenteBotao>
      </div>

      <p class="flex items-start gap-2 m-0 text-sm text-n-slate-11">
        <span
          aria-hidden="true"
          class="i-lucide-lock size-4 mt-0.5 shrink-0 text-n-slate-11"
        />
        {{ t(`${NS}.FORM.COFRE`) }}
      </p>
      <p class="m-0 text-sm text-n-slate-11">
        {{ t(`${NS}.FORM.NAO_SABE`) }}
      </p>
    </form>

    <section
      data-o-que-acontece
      :aria-labelledby="`${base}-depois`"
      :class="CARTAO"
    >
      <h2
        :id="`${base}-depois`"
        class="m-0 text-lg font-semibold text-n-slate-12"
      >
        {{ t(`${NS}.DEPOIS.TITULO`) }}
      </h2>
      <ol class="flex flex-col gap-4 p-0 m-0 list-none">
        <li v-for="(item, i) in DEPOIS" :key="item" class="flex gap-3">
          <span
            aria-hidden="true"
            class="flex items-center justify-center text-sm font-semibold rounded-full shrink-0 size-7 bg-n-blue-3 text-n-blue-11"
          >
            {{ i + 1 }}
          </span>
          <div class="flex flex-col gap-0.5 min-w-0">
            <span class="text-base font-semibold text-n-slate-12">
              {{ t(`${NS}.DEPOIS.${item}.TITULO`) }}
            </span>
            <span class="text-sm text-n-slate-11">
              {{ t(`${NS}.DEPOIS.${item}.TEXTO`) }}
            </span>
          </div>
        </li>
      </ol>
    </section>
  </div>

  <!-- Conectando: as etapas, que mudam sozinhas. -->
  <section
    v-else-if="tela === 'conectando'"
    data-corpo-conectando
    :aria-labelledby="`${base}-falta`"
    :class="CARTAO"
  >
    <div class="flex flex-col gap-1">
      <h2
        :id="`${base}-falta`"
        class="m-0 text-lg font-semibold text-n-slate-12"
      >
        {{ t(`${NS}.CONECTANDO.TITULO`) }}
      </h2>
      <p class="m-0 text-sm text-n-slate-11">
        {{ t(`${NS}.CONECTANDO.TEXTO`) }}
      </p>
    </div>
    <ol
      class="flex flex-col gap-4 p-0 m-0 list-none"
      aria-live="polite"
      data-etapas
    >
      <li
        v-for="(etapa, i) in etapas"
        :key="etapa.chave"
        :data-etapa="etapa.chave"
        :data-estado="etapa.estado"
        :aria-current="etapa.estado === 'agora' ? 'step' : undefined"
        class="flex gap-3"
      >
        <span
          aria-hidden="true"
          class="flex items-center justify-center text-sm font-semibold rounded-full shrink-0 size-7"
          :class="{
            'bg-n-teal-3 text-n-teal-11': etapa.estado === 'feito',
            'bg-n-blue-3 text-n-blue-11': etapa.estado === 'agora',
            'bg-n-alpha-2 text-n-slate-11': etapa.estado === 'depois',
          }"
        >
          <span v-if="etapa.estado === 'feito'" class="i-lucide-check size-4" />
          <span
            v-else-if="etapa.estado === 'agora'"
            class="i-lucide-loader-circle size-4 animate-spin motion-reduce:animate-none"
          />
          <template v-else>{{ i + 1 }}</template>
        </span>
        <div class="flex flex-col gap-0.5 min-w-0">
          <span
            class="text-base font-semibold"
            :class="
              etapa.estado === 'depois' ? 'text-n-slate-11' : 'text-n-slate-12'
            "
          >
            {{ etapa.titulo }}
          </span>
          <span v-if="etapa.texto" class="text-sm text-n-slate-11">
            {{ etapa.texto }}
          </span>
        </div>
      </li>
    </ol>
  </section>

  <!-- Pronta: o que a corretora tem no Aggilizador e a conexão. -->
  <div v-else data-corpo-pronta class="flex flex-col gap-6">
    <!-- Seguradora que não aceita o acesso da corretora (#3703 PR 4): quem, onde arrumar, e que nada para. -->
    <section
      v-if="recusa"
      data-recusa
      :aria-labelledby="`${base}-recusa`"
      class="flex items-start gap-4 p-5 shadow-sm rounded-2xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6"
    >
      <span
        aria-hidden="true"
        class="flex items-center justify-center rounded-xl shrink-0 size-10 bg-n-amber-3 text-n-amber-11"
      >
        <span class="i-lucide-key-round size-5" />
      </span>
      <div class="flex flex-col gap-2 min-w-0">
        <h2
          :id="`${base}-recusa`"
          class="m-0 text-base font-semibold text-n-slate-12"
        >
          {{ recusa.titulo }}
        </h2>
        <p
          v-if="recusa.nomes"
          data-recusa-nomes
          class="m-0 text-sm font-medium text-n-slate-12"
        >
          {{ recusa.nomes }}
        </p>
        <p class="m-0 text-sm text-n-slate-12">
          {{
            cotando
              ? t(`${NS}.ALERTA.RECUSA.SEGUE_COTANDO`, { agente: nome })
              : t(`${NS}.ALERTA.RECUSA.SEGUE`)
          }}
        </p>
        <p class="m-0 text-sm text-n-slate-12">
          {{
            canManage
              ? t(`${NS}.ALERTA.RECUSA.ARRUMAR`)
              : t(`${NS}.ALERTA.RECUSA.ARRUMAR_SO_VE`)
          }}
        </p>
        <p v-if="recusa.vista" class="m-0 text-sm text-n-slate-11">
          {{ t(`${NS}.ALERTA.RECUSA.VISTA`, { quando: recusa.vista }) }}
        </p>
      </div>
    </section>

    <section
      data-produtos
      :aria-labelledby="`${base}-produtos`"
      :class="CARTAO"
    >
      <div class="flex flex-wrap items-start justify-between gap-4">
        <div class="flex flex-col gap-1 min-w-0">
          <h2
            :id="`${base}-produtos`"
            class="m-0 text-lg font-semibold text-n-slate-12"
          >
            {{ t(`${NS}.PRODUTOS.TITULO`) }}
          </h2>
          <p v-if="!semProduto" class="m-0 text-sm text-n-slate-11">
            {{
              t(
                `${NS}.PRODUTOS.LIDOS`,
                { n: produtos.length, quando: lidos },
                produtos.length
              )
            }}
          </p>
          <p
            v-if="comAgente && produtosDoAgente.length"
            data-agente-cota
            class="m-0 text-sm text-n-slate-11"
          >
            {{
              t(
                cotando ? `${NS}.PRODUTOS.COTA` : `${NS}.PRODUTOS.VAI_COTAR`,
                {
                  agente: nome,
                  n: produtosDoAgente.length,
                  lista: listaDoAgente,
                },
                produtosDoAgente.length
              )
            }}
          </p>
        </div>
        <!-- Sem produto, o "Conferir agora" fica só no topo, junto do passo. -->
        <AgenteBotao
          v-if="canManage && !semProduto"
          data-conferir-agora
          variante="contorno"
          :carregando="enviando"
          :desabilitado="conferindo"
          @click="conferirAgora"
        >
          {{
            conferindo
              ? t(`${NS}.PRODUTOS.CONFERINDO`)
              : t(`${NS}.PRODUTOS.CONFERIR`)
          }}
        </AgenteBotao>
      </div>

      <div
        v-if="conferindo"
        data-lendo-produtos
        role="status"
        class="flex items-start gap-3 p-4 rounded-2xl bg-n-blue-2 ring-1 ring-inset ring-n-blue-6"
      >
        <span
          aria-hidden="true"
          class="i-lucide-refresh-cw size-5 shrink-0 text-n-blue-11 animate-spin motion-reduce:animate-none"
        />
        <div class="flex flex-col gap-1 min-w-0">
          <p class="m-0 text-base font-semibold text-n-slate-12">
            {{ t(`${NS}.PRODUTOS.LENDO.TITULO`) }}
          </p>
          <p class="m-0 text-sm text-n-slate-12">
            {{
              cotando
                ? t(`${NS}.PRODUTOS.LENDO.TEXTO_COTANDO`, { agente: nome })
                : t(`${NS}.PRODUTOS.LENDO.TEXTO`)
            }}
          </p>
        </div>
      </div>

      <div
        v-if="conferirFalhou"
        data-conferir-falhou
        role="alert"
        class="flex items-start gap-3 p-4 rounded-2xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6"
      >
        <span
          aria-hidden="true"
          class="i-lucide-triangle-alert size-5 shrink-0 text-n-amber-11"
        />
        <p class="m-0 text-sm text-n-slate-12">
          {{ t(`${NS}.PRODUTOS.CONFERIR_FALHOU`) }}
        </p>
      </div>

      <ul class="grid gap-3 p-0 m-0 list-none sm:grid-cols-2 xl:grid-cols-3">
        <li
          v-for="produto in produtosEmOrdem"
          :key="produto.product"
          data-produto
          :data-cota="comAgente && !agenteCota(produto) ? 'nao' : 'sim'"
          :data-alerta="alertaDo(produto) || undefined"
          class="flex flex-col gap-1 p-4 rounded-xl ring-1 ring-inset"
          :class="[
            comAgente && !agenteCota(produto) ? 'bg-n-alpha-1' : 'bg-n-solid-1',
            alertaDo(produto)
              ? 'ring-n-amber-6'
              : 'ring-n-weak dark:ring-n-slate-6',
          ]"
        >
          <div class="flex flex-wrap items-center justify-between gap-2">
            <span class="text-base font-semibold text-n-slate-12">
              {{ rotulo(produto) }}
            </span>
            <span
              v-if="comAgente && !agenteCota(produto)"
              data-nao-cota
              class="px-2 py-0.5 text-xs font-medium rounded-full bg-n-alpha-2 text-n-slate-11"
            >
              {{ t(`${NS}.PRODUTOS.NAO_COTA`, { agente: nome }) }}
            </span>
            <span
              v-else-if="alertaDo(produto)"
              data-selo-alerta
              class="px-2 py-0.5 text-xs font-medium rounded-full bg-n-amber-3 text-n-amber-11"
            >
              {{ seloDo(produto) }}
            </span>
          </div>
          <span class="text-sm text-n-slate-11">
            {{ contagemDo(produto) }}
          </span>
          <span
            v-if="alertaDo(produto) && produto.recusadas.length"
            data-recusou-no-produto
            class="text-sm text-n-slate-12"
          >
            {{
              t(
                `${NS}.ALERTA.PRODUTO.RECUSOU`,
                { nomes: emLista(produto.recusadas.map(r => r.nome)) },
                produto.recusadas.length
              )
            }}
          </span>
          <span
            v-else-if="alertaDo(produto) === 'sem_seguradora'"
            data-conferir-seguradoras
            class="text-sm text-n-slate-12"
          >
            {{
              t(
                canManage
                  ? `${NS}.ALERTA.PRODUTO.CONFERIR`
                  : `${NS}.ALERTA.PRODUTO.CONFERIR_SO_VE`,
                { produto: rotulo(produto) }
              )
            }}
          </span>
        </li>
      </ul>
      <p
        v-if="semProduto && produtosLidos"
        data-sem-produto
        class="m-0 p-4 text-sm rounded-xl bg-n-alpha-1 text-n-slate-11"
      >
        {{ t(`${NS}.ALERTA.SEM_PRODUTO.VAZIO`) }}
      </p>
      <!-- O "não cota" explicado, com o mesmo texto da aba Agente: a pessoa não acha que quebrou nem procura um botão. -->
      <p
        v-if="comAgente && produtosDoAgente.length < produtos.length"
        data-outros-produtos
        class="m-0 text-sm text-n-slate-11"
      >
        {{ t('INSURANCE.AGENTE_NOVO.COTA.OUTROS', { agente: nome }) }}
      </p>
      <p v-if="canManage && !semProduto" class="m-0 text-sm text-n-slate-11">
        {{ t(`${NS}.PRODUTOS.RODAPE`) }}
      </p>
    </section>

    <section
      data-sua-conexao
      :aria-labelledby="`${base}-conexao`"
      :class="CARTAO"
    >
      <div class="flex flex-col gap-1">
        <h2
          :id="`${base}-conexao`"
          class="m-0 text-lg font-semibold text-n-slate-12"
        >
          {{ t(`${NS}.CONEXAO.TITULO`) }}
        </h2>
        <p class="m-0 text-sm text-n-slate-11">
          {{
            comAgente
              ? t(`${NS}.CONEXAO.TEXTO`, { agente: nome })
              : t(`${NS}.CONEXAO.TEXTO_SEM_AGENTE`)
          }}
        </p>
      </div>
      <div
        class="flex flex-col divide-y rounded-xl ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 divide-n-weak dark:divide-n-slate-6"
      >
        <div class="flex items-center gap-3 p-4">
          <span
            aria-hidden="true"
            class="flex items-center justify-center rounded-xl shrink-0 size-10 bg-n-alpha-2 text-n-slate-11"
          >
            <span class="i-lucide-user-round size-5" />
          </span>
          <div class="flex flex-col min-w-0">
            <span
              data-usuario
              class="text-base font-semibold truncate text-n-slate-12"
            >
              {{ conexao.username_hint }}
            </span>
            <span class="text-sm text-n-slate-11">
              {{ t(`${NS}.CONEXAO.USUARIO`) }}
            </span>
          </div>
        </div>
        <div class="flex items-center gap-3 p-4">
          <span
            aria-hidden="true"
            class="flex items-center justify-center rounded-xl shrink-0 size-10 bg-n-teal-3 text-n-teal-11"
          >
            <span class="i-lucide-clock size-5" />
          </span>
          <div class="flex flex-col min-w-0">
            <span class="text-base font-semibold text-n-slate-12">
              {{ t(`${NS}.CONEXAO.FUNCIONANDO`) }}
            </span>
            <span data-conferida class="text-sm text-n-slate-11">
              {{
                conferidaEm
                  ? t(`${NS}.CONEXAO.CONFERE_QUANDO`, { quando: conferidaEm })
                  : t(`${NS}.CONEXAO.CONFERE`)
              }}
            </span>
          </div>
        </div>
      </div>
    </section>
  </div>
</template>
