<script setup>
import { computed, nextTick, onMounted, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useIntervalFn } from '@vueuse/core';
import { useCanManage } from 'dashboard/composables/useCanManage';
import AgenteBotao from '../../../agentes/components/AgenteBotao.vue';
import CampoErro from '../../../agentes/components/CampoErro.vue';
import { CLASSE_DO_CAMPO, anelDoCampo } from '../../../agentes/utils/campo';
import InsuranceConnectionsTab from '../InsuranceConnectionsTab.vue';
import AvisoDeBloqueio from './AvisoDeBloqueio.vue';
import AjudaDaCotacao from './AjudaDaCotacao.vue';
import DesconectarAggilizador from './DesconectarAggilizador.vue';
import DetalhesParaOSuporte from './DetalhesParaOSuporte.vue';
import { CONNECTION_STATES } from '../../insuranceContract';
import { useConexaoDaCotacao } from './useConexaoDaCotacao';
import { quando } from './quando';
import { useFalhaDaConexao } from './useFalhaDaConexao';
import { usuarioCurto } from './usuarioCurto';
import { useAlertasDaConexao } from './useAlertasDaConexao';
import AvisoDeRecusa from './AvisoDeRecusa.vue';
import ProdutoDaConexao from './ProdutoDaConexao.vue';
import ProdutosVazios from './ProdutosVazios.vue';

// #3703 PR 1 — o corpo da aba Conexão com o Aggilizador no desenho novo, no caminho feliz: a primeira vez (o acesso
// e o que acontece depois), conectando (as etapas, que mudam sozinhas) e pronta (o que a corretora tem no Aggilizador
// e a conexão). #3703 PR 3 e 5: as falhas mostram o mesmo corpo, parado, com a linha do estado em "Sua conexão", o
// "Desconectar" (com confirmação) e os "Detalhes para o suporte". Com os alertas do PR 4, nenhum estado conhecido
// cai mais na aba antiga: ela fica só para um status que a tela não conhece.
const { t, te } = useI18n();
const NS = 'INSURANCE.CONEXAO_NOVA';
const canManage = useCanManage('insurance_manage');
const base = `conexao-${useId()}`;

const {
  conexao,
  agente,
  status,
  produtos,
  agenteCota,
  conferindo,
  situacaoDoAgente,
  enviando,
  erroAoConectar,
  conferirFalhou,
  erroAoTrocar,
  usuarioDigitado,
  usuarioMostrado,
  nivelDaSenha,
  recusas,
  foraDesde,
  trocarSenha,
  telaPara,
  carregar,
  reler,
  conectar,
  conferirAgora,
  trocar,
  retomar,
} = useConexaoDaCotacao();

onMounted(carregar);
const { semProduto, cotaDeFato, listaQueCota, alertaDo, recusaNoTopo } =
  useAlertasDaConexao();

const tela = computed(() => telaPara(canManage.value));
// Saiu da aba antiga (o problema se resolveu lá): a tela nova volta a acompanhar a conexão.
watch(tela, (agora, antes) => {
  if (antes === 'antiga' && agora !== 'antiga') retomar();
});
const nome = computed(
  () => agente.value?.name?.trim() || t('INSURANCE.AGENTE_NOVO.SEM_NOME')
);
// Cotando de fato: com o agente pronto e alguma seguradora aceitando (#3703 PR 4).
const cotando = computed(() => cotaDeFato.value);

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

// #3703 PR 2 — o Aggilizador recusou o acesso antes de a conexão ler qualquer coisa: o mesmo formulário, com o
// aviso no alto. O servidor guarda o usuário de antes e só devolve o mascarado: a tela mostra "Usuário: co•••" com
// "Trocar o usuário", e o campo só aparece ao tocar (o mascarado dentro do campo parecia já preenchido).
const senhaPrimeira = computed(() => tela.value === 'senha_primeira');
const usuarioGuardado = computed(
  () => senhaPrimeira.value && Boolean(usuarioMostrado.value)
);
const trocarUsuario = ref(false);
const pedeUsuario = computed(
  () => !usuarioGuardado.value || trocarUsuario.value
);
// Na 3ª recusa seguida, os campos só voltam depois de a pessoa conferir no próprio Aggilizador (decisão 10).
const conferiuNoAggilizador = ref(false);
// Cada recusa nova volta a travar: a liberação vale para uma tentativa, não para todas.
watch(recusas, () => {
  conferiuNoAggilizador.value = false;
});
const travado = computed(
  () =>
    senhaPrimeira.value &&
    nivelDaSenha.value === 'terceira' &&
    !conferiuNoAggilizador.value
);
// Depois do "Já testei", a recusa vira instrução ("digite o acesso que funcionou"): sem a caixa vermelha, que para
// essa pessoa quer dizer "deu errado de novo".
const liberado = computed(
  () =>
    senhaPrimeira.value &&
    nivelDaSenha.value === 'terceira' &&
    conferiuNoAggilizador.value
);
// Na primeira conexão o erro pode estar no usuário, não só na senha: os textos falam do acesso.
const avisoDaRecusa = computed(() => {
  const S = `${NS}.SENHA`;
  // O título segue o campo que está na tela: com o usuário guardado, só a senha.
  if (liberado.value && !pedeUsuario.value)
    return {
      titulo: t(`${S}.LIBERADO.TITULO`),
      texto: t(`${S}.LIBERADO.TEXTO_USUARIO_GUARDADO`),
    };
  if (liberado.value)
    return {
      titulo: t(`${S}.LIBERADO.TITULO_ACESSO`),
      texto: t(`${S}.LIBERADO.TEXTO_ACESSO`),
    };
  if (nivelDaSenha.value === 'terceira')
    return {
      titulo: t(`${S}.PRIMEIRA.TERCEIRA_TITULO`),
      texto: t(`${S}.PRIMEIRA.TERCEIRA_TEXTO`),
    };
  if (nivelDaSenha.value === 'de_novo')
    return {
      titulo: t(`${S}.PRIMEIRA.DE_NOVO_TITULO`),
      texto: t(`${S}.PRIMEIRA.DE_NOVO_TEXTO`),
    };
  return { titulo: t(`${S}.PRIMEIRA.TITULO`), texto: t(`${S}.PRIMEIRA.TEXTO`) };
});
// A próxima recusa trava o formulário: na 2ª, e depois do "Já testei" na 3ª.
const avisoDeBloqueio = computed(() =>
  senhaPrimeira.value && (nivelDaSenha.value === 'de_novo' || liberado.value)
    ? t(`${NS}.SENHA.AVISO_BLOQUEIO`)
    : ''
);

// O envio não voltou. Travado (o servidor recebeu e já contou a 3ª recusa), o cartão da recusa fica, porque é ele que
// tem o "Já testei" e o suporte: o erro pediria para tocar num botão que não está na tela.
const erroDoEnvio = computed(() =>
  senhaPrimeira.value
    ? erroAoTrocar.value && !travado.value
    : erroAoConectar.value
);

const formPrimeira = ref(null);
// O foco vai para o campo em que a pessoa vai agir (teclado, leitor de tela e o teclado do celular).
// Onde termina a área visível em volta do elemento: a da caixa que rola (no celular, a barra de baixo do app cobre o
// fim da janela), ou a da janela.
const fundoVisivel = el => {
  for (let n = el.parentElement; n; n = n.parentElement) {
    if (['auto', 'scroll'].includes(getComputedStyle(n).overflowY))
      return Math.min(n.getBoundingClientRect().bottom, window.innerHeight);
  }
  return window.innerHeight;
};
// Se o botão da vez ficou abaixo da tela (no celular), a tela rola até o título da recusa: a partir dele, o aviso, o
// campo e o botão cabem juntos. Com o botão à vista (computador), nada rola.
const focar = async seletor => {
  await nextTick();
  const el = formPrimeira.value?.querySelector(seletor);
  if (!el) return;
  if (seletor !== '[data-titulo-recusa]') {
    el.focus();
    return;
  }
  const botao = formPrimeira.value.querySelector(
    '[data-conectar], [data-ja-conferi]'
  );
  if (botao && botao.getBoundingClientRect().bottom > fundoVisivel(botao))
    el.scrollIntoView?.({ block: 'start', behavior: 'smooth' });
  el.focus({ preventScroll: true });
};
// O envio desta tela voltou recusado (o "Conectando" deu lugar ao formulário, ou a recusa chegou na hora): o foco
// vai para o título da recusa, que diz o que houve. No campo, não: no celular o teclado cobriria o aviso.
const enviouNaTela = ref(false);
watch([tela, recusas], () => {
  if (senhaPrimeira.value && enviouNaTela.value) focar('[data-titulo-recusa]');
});
const jaTestei = () => {
  conferiuNoAggilizador.value = true;
  focar('[data-campo-senha]');
};
// O campo abre com o usuário digitado nesta visita, para a pessoa corrigir em vez de redigitar.
const usuarioMudou = () => {
  trocarUsuario.value = true;
  usuario.value = usuarioDigitado.value;
  focar('[data-campo-usuario]');
};
const usuarioMesmo = () => {
  trocarUsuario.value = false;
  usuario.value = '';
  faltando.value = faltando.value.filter(c => c !== 'usuario');
  focar('[data-campo-senha]');
};

const enviar = async () => {
  const username = usuario.value.trim();
  const password = senha.value;
  faltando.value = [
    !username && pedeUsuario.value && 'usuario',
    !password && 'senha',
  ].filter(Boolean);
  if (faltando.value.length) return;
  enviouNaTela.value = true;
  const foi = senhaPrimeira.value
    ? await trocarSenha({
        username: pedeUsuario.value ? username : undefined,
        password,
      })
    : await conectar({ username, password });
  if (foi) {
    // A senha só existe no campo enquanto a pessoa digita.
    senha.value = '';
    enviosFalhos.value = 0;
    if (senhaPrimeira.value) {
      usuario.value = '';
      trocarUsuario.value = false;
    }
  } else {
    enviosFalhos.value += 1;
  }
};

// Travada (a 3ª recusa) e depois do "Já testei", o recado é o próprio título do formulário, como na senha nova do
// topo: o título não manda entrar enquanto a tela espera.
const tituloDaRecusa = computed(() => travado.value || liberado.value);

const DEPOIS = ['ENTRAR', 'LER', 'PRONTO'];
// O espaço no fim da senha (copiada de algum lugar) é avisado na hora, embaixo do campo, em vez de uma dica fixa.
const senhaComEspaco = computed(() => senha.value !== senha.value.trimEnd());

// ---- Senha recusada ou outra falha numa conexão que já cotava: a lista fica, parada ----
const { config: falha, parada } = useFalhaDaConexao();
const parado = computed(() => tela.value === 'senha_recusada' || parada.value);
const recusouEm = computed(() => quando(t, foraDesde.value));
// A lista do que a corretora tem só aparece se a conexão já leu alguma vez: numa falha da primeira leitura, não há o
// que listar, e "0 produtos" pareceria que a corretora não tem nada.
const mostraProdutos = computed(() => !falha.value || parado.value);
// Em toda tela de falha, a conexão é relida a cada minuto: quando o servidor resolve (o Aggilizador voltou, a equipe
// consertou, quem cuida trocou a senha), a tela muda sozinha, sem a pessoa recarregar a página.
const RELER_MS = 60 * 1000;
const releitura = useIntervalFn(reler, RELER_MS, { immediate: false });
watch(
  () => Boolean(falha.value),
  emFalha => (emFalha ? releitura.resume() : releitura.pause()),
  { immediate: true }
);
// A conexão existe (há usuário guardado): o cartão "Sua conexão" e os detalhes aparecem. Quem só vê a conta sem
// conexão, ou a conta sem cofre que nunca conectou, não têm conexão para mostrar.
const temConexao = computed(
  () => status.value !== CONNECTION_STATES.NOT_CONFIGURED
);
// A linha do estado em "Sua conexão": funcionando, a senha recusada (PR 2) ou o estado da falha (PR 3).
const TOM_DO_ESTADO = {
  teal: 'bg-n-teal-3 text-n-teal-11',
  rubi: 'bg-n-ruby-3 text-n-ruby-11',
  ambar: 'bg-n-amber-3 text-n-amber-11',
  azul: 'bg-n-blue-3 text-n-blue-11',
};
const estadoDaConexao = computed(() => {
  if (tela.value === 'senha_recusada') {
    return {
      chave: 'recusada',
      titulo: t(`${NS}.CONEXAO.RECUSADA`),
      texto: recusouEm.value
        ? t(`${NS}.CONEXAO.RECUSOU_QUANDO`, { quando: recusouEm.value })
        : t(`${NS}.CONEXAO.RECUSOU`),
      tom: 'rubi',
      icone: 'i-lucide-key-round',
    };
  }
  if (falha.value?.estado) return { chave: tela.value, ...falha.value.estado };
  return null;
});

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
const comAgente = computed(() =>
  ['cotando', 'sem_canal', 'pausado', 'sem_produto'].includes(
    situacaoDoAgente.value
  )
);
// Com agente, a grade tem só o que ele cota (os outros viram uma linha embaixo): com alerta primeiro, depois mais
// seguradoras primeiro.
const produtosEmOrdem = computed(() =>
  produtos.value
    .filter(p => !comAgente.value || agenteCota(p))
    .sort(
      (a, b) =>
        Number(Boolean(alertaDo(b))) - Number(Boolean(alertaDo(a))) ||
        b.seguradoras - a.seguradoras
    )
);
const emLista = nomes => {
  if (nomes.length < 2) return nomes.join('');
  return t(`${NS}.PRODUTOS.LISTA`, {
    primeiros: nomes.slice(0, -1).join(', '),
    ultimo: nomes[nomes.length - 1],
  });
};
// Só o que tem seguradora cotando: o mesmo número do topo.
const listaDoAgente = computed(() => emLista(listaQueCota.value.map(rotulo)));
const naoCota = computed(() =>
  comAgente.value
    ? emLista(produtos.value.filter(p => !agenteCota(p)).map(rotulo))
    : ''
);
// ---- Conferindo a senha nova ----
const etapasDaSenha = computed(() => {
  const entrou = status.value === CONNECTION_STATES.DISCOVERING;
  return [
    {
      chave: 'entrando',
      estado: entrou ? 'feito' : 'agora',
      titulo: t(`${NS}.SENHA.CONFERINDO.ENTRANDO`),
    },
    {
      chave: 'lendo',
      estado: entrou ? 'agora' : 'depois',
      titulo: t(`${NS}.CONECTANDO.LENDO`),
    },
    {
      chave: 'pronto',
      estado: 'depois',
      titulo: cotando.value
        ? t(`${NS}.SENHA.CONFERINDO.PRONTO`, { agente: nome.value })
        : t(`${NS}.SENHA.CONFERINDO.PRONTO_SEM_AGENTE`),
    },
  ];
});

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

  <!-- A leitura falhou, ou a pessoa não pode conectar aqui sem conexão nenhuma: o problema e o passo estão no topo. -->
  <template
    v-else-if="
      tela === 'nao_abriu' ||
      (['so_ve_primeira', 'sem_cofre'].includes(tela) && !temConexao)
    "
  />

  <InsuranceConnectionsTab v-else-if="tela === 'antiga'" @mudou="trocar" />

  <!-- Primeira vez: o acesso e o que acontece depois. -->
  <div
    v-else-if="tela === 'primeira' || senhaPrimeira"
    data-corpo-primeira
    :data-senha-recusada="senhaPrimeira ? nivelDaSenha : undefined"
    class="grid items-start gap-6"
    :class="
      senhaPrimeira ? 'max-w-3xl' : 'lg:grid-cols-[minmax(0,3fr)_minmax(0,2fr)]'
    "
  >
    <form
      ref="formPrimeira"
      data-form-primeira
      :aria-labelledby="`${base}-titulo`"
      :class="CARTAO"
      novalidate
      @submit.prevent="enviar"
    >
      <div class="flex flex-col gap-1">
        <!-- Depois do "Já testei", a instrução é o próprio título do formulário: um título só, não dois. -->
        <h2
          :id="`${base}-titulo`"
          :data-titulo-recusa="tituloDaRecusa ? '' : undefined"
          :tabindex="tituloDaRecusa ? -1 : undefined"
          :aria-describedby="tituloDaRecusa ? `${base}-apoio` : undefined"
          class="m-0 text-lg font-semibold text-n-slate-12 focus:outline-none"
        >
          {{ tituloDaRecusa ? avisoDaRecusa.titulo : t(`${NS}.FORM.TITULO`) }}
        </h2>
        <!-- Na recusa, quem explica é o cartão: o apoio repetiria a mesma frase logo acima dele. -->
        <p
          v-if="!senhaPrimeira || tituloDaRecusa"
          :id="`${base}-apoio`"
          class="m-0 text-sm text-n-slate-11"
        >
          {{ tituloDaRecusa ? avisoDaRecusa.texto : t(`${NS}.FORM.TEXTO`) }}
        </p>
      </div>

      <div v-if="travado" class="flex flex-wrap gap-3">
        <AgenteBotao data-ja-conferi tamanho="lg" @click="jaTestei">
          {{ t(`${NS}.SENHA.TERCEIRA.BOTAO`) }}
        </AgenteBotao>
        <AjudaDaCotacao motivo="SENHA" />
      </div>

      <!-- Um cartão por vez: a recusa (com o aviso do bloqueio dentro dela) ou, se o envio não voltou, o erro.
           Travada ou depois do "Já testei", o recado já está no título do formulário e o cartão sai. -->
      <div
        v-if="senhaPrimeira && !erroDoEnvio && !tituloDaRecusa"
        data-recusa-primeira
        role="alert"
        class="flex items-start gap-3 p-4 rounded-2xl bg-n-ruby-2 ring-1 ring-inset ring-n-ruby-6"
      >
        <span
          aria-hidden="true"
          class="i-lucide-circle-alert size-5 shrink-0 text-n-ruby-11"
        />
        <div class="flex flex-col gap-1 min-w-0">
          <p
            data-titulo-recusa
            tabindex="-1"
            class="m-0 text-base font-semibold text-n-slate-12 focus:outline-none"
          >
            {{ avisoDaRecusa.titulo }}
          </p>
          <p class="m-0 text-sm text-n-slate-12">
            {{ avisoDaRecusa.texto }}
          </p>
          <AvisoDeBloqueio
            v-if="avisoDeBloqueio"
            embutido
            :texto="avisoDeBloqueio"
          />
        </div>
      </div>

      <AvisoDeBloqueio
        v-if="avisoDeBloqueio && liberado && !erroDoEnvio"
        :texto="avisoDeBloqueio"
      />

      <div
        v-if="erroDoEnvio"
        data-erro-ao-conectar
        role="alert"
        class="flex items-start gap-3 p-4 rounded-2xl bg-n-ruby-2 ring-1 ring-inset ring-n-ruby-6"
      >
        <span
          aria-hidden="true"
          class="i-lucide-circle-alert size-5 shrink-0 text-n-ruby-11"
        />
        <div class="flex flex-col items-start gap-1 min-w-0">
          <p class="m-0 text-base font-semibold text-n-slate-12">
            {{ t(`${NS}.FORM.ERRO.TITULO`) }}
          </p>
          <p class="m-0 text-sm text-n-slate-12">
            {{ t(`${NS}.FORM.ERRO.TEXTO`) }}
          </p>
          <!-- Na 2ª vez, o suporte como link: o botão principal continua à vista no celular. -->
          <AjudaDaCotacao
            v-if="enviosFalhos > 1"
            data-erro-de-novo
            motivo="NAO_CONECTOU"
            variante="link"
            :rotulo="t(`${NS}.FORM.ERRO.AJUDA`)"
          />
        </div>
      </div>

      <!-- Depois de uma recusa, uma coluna só, como na senha nova do topo: o campo da senha não fica cortado ao meio. -->
      <div
        v-if="!travado"
        :class="
          senhaPrimeira
            ? 'flex flex-col w-full max-w-xl gap-4'
            : 'grid gap-4 md:grid-cols-2'
        "
      >
        <div
          v-if="!pedeUsuario"
          class="flex flex-wrap items-center gap-x-3 md:col-span-2"
        >
          <span data-usuario-guardado class="text-sm text-n-slate-12">
            {{
              t(`${NS}.SENHA.FORM.MESMO_USUARIO`, {
                usuario: usuarioMostrado,
              })
            }}
          </span>
          <button
            type="button"
            data-usuario-mudou
            class="p-0 text-sm font-medium bg-transparent border-0 rounded min-h-11 text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            :disabled="enviando"
            @click="usuarioMudou"
          >
            {{ t(`${NS}.SENHA.FORM.USUARIO_MUDOU`) }}
          </button>
        </div>
        <div v-else class="flex flex-col gap-1">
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
          <!-- Logo abaixo do campo: desfaz o "Trocar o usuário" e volta ao usuário guardado. -->
          <button
            v-if="usuarioGuardado"
            type="button"
            data-usuario-mesmo
            class="self-start p-0 text-sm font-medium bg-transparent border-0 rounded min-h-11 text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            :disabled="enviando"
            @click="usuarioMesmo"
          >
            {{ t(`${NS}.SENHA.FORM.USUARIO_MESMO`) }}
          </button>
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
              autocomplete="off"
              autocapitalize="none"
              autocorrect="off"
              spellcheck="false"
              class="pe-12"
              :disabled="enviando"
              :aria-invalid="faltando.includes('senha') ? 'true' : 'false'"
              :aria-describedby="
                [
                  faltando.includes('senha') && `${base}-senha-erro`,
                  senhaComEspaco && `${base}-senha-espaco`,
                ]
                  .filter(Boolean)
                  .join(' ') || undefined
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
          <p
            v-if="senhaComEspaco"
            :id="`${base}-senha-espaco`"
            data-senha-com-espaco
            class="flex items-start gap-2 m-0 text-sm text-n-slate-11"
          >
            <span
              aria-hidden="true"
              class="i-lucide-info size-4 mt-0.5 shrink-0 text-n-amber-11"
            />
            {{ t(`${NS}.FORM.ESPACO_NO_FIM`) }}
          </p>
        </div>
      </div>

      <div v-if="!travado">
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

      <!-- Travado não há campo de senha: o cofre e o "quem cuida sabe" (que competiria com o suporte) saem. -->
      <template v-if="!travado">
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
      </template>
    </form>

    <!-- Depois de uma recusa, uma coluna só: o que acontece depois já não é a pergunta da pessoa. -->
    <section
      v-if="!senhaPrimeira"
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

  <!-- Conferindo a senha nova: as etapas, como na primeira vez. -->
  <section
    v-else-if="tela === 'conferindo_senha'"
    data-corpo-conferindo-senha
    :aria-labelledby="`${base}-conferindo`"
    :class="CARTAO"
  >
    <div class="flex flex-col gap-1">
      <h2
        :id="`${base}-conferindo`"
        class="m-0 text-lg font-semibold text-n-slate-12"
      >
        {{ t(`${NS}.SENHA.CONFERINDO.TITULO`) }}
      </h2>
      <p class="m-0 text-sm text-n-slate-11">
        {{ t(`${NS}.SENHA.CONFERINDO.TEXTO`) }}
      </p>
    </div>
    <ol
      class="flex flex-col gap-4 p-0 m-0 list-none"
      aria-live="polite"
      data-etapas
    >
      <li
        v-for="(etapa, i) in etapasDaSenha"
        :key="etapa.chave"
        :data-etapa="etapa.chave"
        :data-estado="etapa.estado"
        :aria-current="etapa.estado === 'agora' ? 'step' : undefined"
        class="flex items-center gap-3"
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
        <span
          class="text-base font-semibold"
          :class="
            etapa.estado === 'depois' ? 'text-n-slate-11' : 'text-n-slate-12'
          "
        >
          {{ etapa.titulo }}
        </span>
      </li>
    </ol>
  </section>

  <!-- Pronta: o que a corretora tem no Aggilizador e a conexão. Com a senha recusada ou outra falha, a mesma lista,
       parada, e o estado da falha em "Sua conexão": a falha vence o alerta das seguradoras. -->
  <div
    v-else
    data-corpo-pronta
    :data-parado="parado ? 'sim' : undefined"
    :data-tela="tela"
    class="flex flex-col gap-6"
  >
    <!-- O alerta das seguradoras é da conexão pronta: numa falha ele mandaria conferir produtos que não estão cotando. -->
    <AvisoDeRecusa v-if="tela === 'pronta' && !recusaNoTopo" />
    <section
      v-if="mostraProdutos"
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
            v-if="comAgente && listaQueCota.length && !parado"
            data-agente-cota
            class="m-0 text-sm text-n-slate-11"
          >
            {{
              t(
                cotando ? `${NS}.PRODUTOS.COTA` : `${NS}.PRODUTOS.VAI_COTAR`,
                {
                  agente: nome,
                  n: listaQueCota.length,
                  lista: listaDoAgente,
                },
                listaQueCota.length
              )
            }}
          </p>
        </div>
        <AgenteBotao
          v-if="canManage && !semProduto && !recusaNoTopo && !parado"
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

      <p
        v-if="parado"
        data-lista-parada
        class="flex items-start gap-2 m-0 text-sm text-n-slate-11"
      >
        <span
          aria-hidden="true"
          class="i-lucide-pause size-4 mt-0.5 shrink-0 text-n-slate-11"
        />
        {{
          t(
            `${NS}.PRODUTOS.${tela === 'senha_recusada' ? 'PARADO' : 'PARADO_CONEXAO'}`
          )
        }}
      </p>

      <ul
        v-if="produtosEmOrdem.length"
        class="grid gap-3 p-0 m-0 list-none sm:grid-cols-2 xl:grid-cols-3"
      >
        <ProdutoDaConexao
          v-for="produto in produtosEmOrdem"
          :key="produto.product"
          :produto="produto"
          :rotulo="rotulo(produto)"
          :parado="parado"
        />
      </ul>
      <ProdutosVazios />
      <!-- O "não cota" explicado, com o mesmo texto da aba Agente: a pessoa não acha que quebrou nem procura um botão. -->
      <p
        v-if="naoCota && !parado"
        data-outros-produtos
        class="m-0 text-sm text-n-slate-11"
      >
        {{
          t(`${NS}.ALERTA.PRODUTO.NAO_COTA_LISTA`, {
            agente: nome,
            lista: naoCota,
          })
        }}
      </p>
      <p
        v-if="canManage && !semProduto && !parado"
        class="m-0 text-sm text-n-slate-11"
      >
        {{ t(`${NS}.PRODUTOS.RODAPE`) }}
      </p>
    </section>

    <section
      v-if="temConexao"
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
              {{ usuarioCurto(conexao.username_hint) }}
            </span>
            <span class="text-sm text-n-slate-11">
              {{ t(`${NS}.CONEXAO.USUARIO`) }}
            </span>
          </div>
        </div>
        <div
          v-if="estadoDaConexao"
          data-estado-da-conexao
          :data-estado="estadoDaConexao.chave"
          :data-conexao-recusada="
            estadoDaConexao.chave === 'recusada' ? '' : undefined
          "
          class="flex items-center gap-3 p-4"
        >
          <span
            aria-hidden="true"
            class="flex items-center justify-center rounded-xl shrink-0 size-10"
            :class="TOM_DO_ESTADO[estadoDaConexao.tom]"
          >
            <span class="size-5" :class="estadoDaConexao.icone" />
          </span>
          <div class="flex flex-col min-w-0">
            <span class="text-base font-semibold text-n-slate-12">
              {{ estadoDaConexao.titulo }}
            </span>
            <span class="text-sm text-n-slate-11">
              {{ estadoDaConexao.texto }}
            </span>
          </div>
        </div>
        <div v-else-if="!falha" class="flex items-center gap-3 p-4">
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
      <DesconectarAggilizador v-if="canManage" class="-mt-1" />
    </section>

    <DetalhesParaOSuporte v-if="temConexao" />
  </div>
</template>
