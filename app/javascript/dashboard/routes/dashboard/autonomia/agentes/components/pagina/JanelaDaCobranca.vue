<script setup>
import { computed, nextTick, onBeforeUnmount, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import ContratadosAPI from 'dashboard/api/autonomia/contratados';
import AgenteBotao from '../AgenteBotao.vue';
import AgenteErro from '../AgenteErro.vue';
import { SITUACAO, comProprio } from '../../utils/planoDoContratado';

// #3719 PR 2 — a confirmação antes de aceitar ou parar a cobrança do agente contratado (decisões 5 e 11). O texto é o
// do servidor (`Planos::Cobranca`), o mesmo que fica gravado com o toque: título, os itens (preço, a partir de quando
// cobra, como parar; ou até quando atende e o que acontece depois) e a linha "Vai ficar registrado".
//
// Caminhos:
// - abre buscando a janela de agora. Se ela não vale mais (outra aba já aceitou), a página se atualiza e a janela
//   fecha; se a busca falha, tenta mais uma vez sozinha e, falhando de novo, "Tentar de novo" no rodapé, com o foco
//   (#3896), e nada mudou;
// - um toque só vale: o botão espera enquanto grava (#3719, tela "aceite-guardando");
// - o preço ou uma data mudou com a janela aberta (409): a janela nova aparece no lugar, com o aviso, para conferir;
// - recusa (403, 422): a mensagem do servidor, com "Fechar";
// - falha de rede ou do servidor: a resposta pode ter se perdido com o pedido gravado. A janela confere com o servidor
//   antes de dizer o que aconteceu: valeu (fecha e atualiza a página), não valeu (o que continua igual: nada foi
//   cobrado) ou ainda não sabemos. E tenta de novo sozinha, em 5, 15 e 30 segundos, enquanto a janela está aberta (o
//   servidor não grava duas vezes). Enquanto ela vai tentar, o botão espera com "Tentando de novo…", para a janela dar
//   um recado só (#3896); acabadas as tentativas, ele volta para tentar na hora.
// `fonte` (#3719 PR 3c): de onde a janela lê e grava. Sem ela, as rotas do agente contratado; a página Cotação passa
// as dela (`autonomia/insurance/plano`), com as mesmas respostas.
const props = defineProps({
  agenteId: { type: [Number, String], default: null },
  nome: { type: String, required: true },
  fonte: { type: Object, default: null },
  // #3912 PR 3: o plano sem agente (a Prospecção) tem os seus textos (`comProprio`).
  proprio: { type: String, default: '' },
});

// `fechada` (#3912 PR 3): a janela fechou, com ou sem o toque (a Prospecção esquece a busca recusada que o OK faria).
const emit = defineEmits(['atualizado', 'fechada']);

const api = computed(
  () =>
    props.fonte || {
      plano: () => ContratadosAPI.plano(props.agenteId),
      aceitar: versao => ContratadosAPI.aceitar(props.agenteId, versao),
      parar: versao => ContratadosAPI.parar(props.agenteId, versao),
    }
);

const { t: tDeTodos, te } = useI18n();
const t = comProprio(tDeTodos, te, props.proprio);
const J = 'AGENTS.CONTRATADOS.PLANO.JANELA';
const ESPERAS = [5000, 15000, 30000];
// #3896: a busca da janela que falha tenta mais uma vez sozinha antes de mostrar o erro.
const ESPERA_AO_ABRIR = 1500;
// #3896: o servidor diz o marcador de cada item por nome curto (`Cobranca::ICONES`); a classe fica aqui, onde o
// Tailwind a enxerga.
const ICONES = {
  preco: 'i-lucide-receipt',
  quando: 'i-lucide-calendar',
  parar: 'i-lucide-hand',
  ate: 'i-lucide-calendar-check',
  pausa: 'i-lucide-circle-pause',
  voltar: 'i-lucide-undo-2',
};

const dialogo = ref(null);
const tipo = ref('aceitar');
const janela = ref(null);
const situacao = ref('');
const estado = ref('carregando');
const aviso = ref('');
// #3849: a recusa é de quem não administra (403): título curto, e a mensagem do servidor (nada mudou, quem decide) embaixo.
const semPapel = ref(false);
// #3912 PR 3: a janela abriu porque a busca nova foi recusada pela pausa: a linha logo abaixo do título diz que a busca
// não foi feita e que o OK a faz na hora, e o subtítulo do servidor desce para cima dos itens a que ele se refere. É
// texto da tela: o que fica gravado com o toque continua o do servidor.
const porBusca = ref(false);
const tentativas = ref(0);
let relogio = null;
const botaoTentar = ref(null);
const avisoMudou = ref(null);
// Cada abertura é uma busca nova: a resposta (ou a falha) de uma abertura anterior não mexe na janela de agora nem no
// relógio dela, que pode estar esperando a nova tentativa de gravar (#3896).
let abertura = 0;

// A janela fechada ou a página trocada param tudo: nenhuma nova tentativa sai sem ninguém olhando.
let desmontado = false;
let aberta = false;
const ativa = () => aberta && !desmontado;

// 'nao_feito' (o servidor confirmou que nada mudou) ou 'sem_resposta' (ainda não sabemos).
const falha = ref('');

const parar = computed(() => tipo.value === 'parar');

// O preço ou uma data mudou: a janela rola até o aviso e põe o foco nele, para ninguém confirmar o texto novo sem ver
// o aviso (a janela rola em tela baixa, #3896).
const mostrarAviso = async () => {
  await nextTick();
  avisoMudou.value?.scrollIntoView?.({ block: 'start' });
  avisoMudou.value?.focus();
};

const pararRelogio = () => {
  clearTimeout(relogio);
  relogio = null;
};

const receber = payload => {
  situacao.value = payload.situacao;
  janela.value = payload.janelas?.[tipo.value] || null;
};

const carregar = async ({ sozinha = false } = {}) => {
  const minha = abertura;
  const atual = () => ativa() && minha === abertura;
  estado.value = 'carregando';
  try {
    const { data } = await api.value.plano();
    if (!atual()) return;
    receber(data.payload);
    if (!janela.value) {
      emit('atualizado', data.payload);
      dialogo.value?.close();
      return;
    }
    estado.value = 'pronta';
  } catch {
    if (!atual()) return;
    if (sozinha) {
      pararRelogio();
      relogio = setTimeout(() => carregar(), ESPERA_AO_ABRIR);
      return;
    }
    estado.value = 'nao_abriu';
    await nextTick();
    botaoTentar.value?.$el?.focus();
  }
};

const abrir = (novoTipo, { porBusca: dadaPorBusca = false } = {}) => {
  abertura += 1;
  tipo.value = novoTipo;
  porBusca.value = dadaPorBusca;
  janela.value = null;
  aviso.value = '';
  semPapel.value = false;
  tentativas.value = 0;
  falha.value = '';
  pararRelogio();
  aberta = true;
  dialogo.value?.open();
  carregar({ sozinha: true });
};

const fechar = () => dialogo.value?.close();

// Falha de rede ou do servidor: tenta de novo sozinha, enquanto a janela está aberta.
const vaiTentar = ref(false);

// A resposta não chegou (rede, 5xx): o pedido pode ter sido gravado. Antes de dizer o que aconteceu, a janela
// confere com o servidor. Sem a janela deste tipo, o pedido valeu (ou a situação mudou): a página se atualiza e a
// janela fecha. Com ela, nada foi gravado. Sem resposta de novo, ainda não sabemos.
const conferir = async enviada => {
  try {
    const { data } = await api.value.plano();
    if (!data.payload.janelas?.[tipo.value]) {
      emit('atualizado', data.payload);
      fechar();
      return 'feito';
    }
    receber(data.payload);
    // Outra versão (o preço, as datas, ou outra pessoa mudou o registro): a nova tentativa sozinha confirmaria o que
    // a pessoa não leu. A janela nova aparece, como no 409, e só um toque novo confirma.
    if (janela.value.versao !== enviada) {
      emit('atualizado', data.payload);
      return 'mudou';
    }
    return 'nao_feito';
  } catch {
    return 'sem_resposta';
  }
};

const confirmarAgora = async () => {
  if (estado.value === 'guardando' || !janela.value || !ativa()) return;
  pararRelogio();
  vaiTentar.value = false;
  estado.value = 'guardando';
  const enviar = parar.value ? api.value.parar : api.value.aceitar;
  const enviada = janela.value.versao;
  try {
    const { data } = await enviar(enviada);
    estado.value = 'pronta';
    emit('atualizado', data.payload);
    fechar();
  } catch (erro) {
    if (desmontado) return;
    const { status, data } = erro?.response || {};
    if (status === 409 && data?.payload) {
      receber(data.payload);
      emit('atualizado', data.payload);
      aviso.value = data.message || '';
      estado.value = janela.value ? 'pronta' : 'recusada';
      if (janela.value) mostrarAviso();
      return;
    }
    if (status === 403 || status === 422) {
      aviso.value = data?.message || '';
      semPapel.value = status === 403;
      estado.value = 'recusada';
      // A situação mudou por fora: a conta foi liberada, a cobrança já não existe (422) ou a pessoa deixou de
      // administrar a conta com a janela aberta (403, #3849). A faixa atrás se atualiza.
      api.value
        .plano()
        .then(({ data: atual }) => emit('atualizado', atual.payload))
        .catch(() => {});
      return;
    }
    const resultado = await conferir(enviada);
    if (resultado === 'feito' || !ativa()) return;
    if (resultado === 'mudou') {
      aviso.value = t(`${J}.MUDOU`);
      estado.value = 'pronta';
      mostrarAviso();
      return;
    }
    falha.value = resultado;
    estado.value = 'falhou';
    // Tentar de novo é seguro: o servidor não grava duas vezes o que já vale.
    if (tentativas.value < ESPERAS.length) {
      const espera = ESPERAS[tentativas.value];
      tentativas.value += 1;
      vaiTentar.value = true;
      relogio = setTimeout(confirmarAgora, espera);
    }
  }
};

const aoFechar = () => {
  emit('fechada');
  aberta = false;
  abertura += 1;
  pararRelogio();
  vaiTentar.value = false;
  estado.value = 'carregando';
};

onBeforeUnmount(() => {
  desmontado = true;
  pararRelogio();
});

const guardando = computed(() => estado.value === 'guardando');

// Enquanto a janela carrega ou não abriu, o título é o da ação, para ninguém ler uma janela sem nome. Recusada, a
// pergunta sai: quem lê não pode respondê-la (#3896).
const descricao = computed(() => {
  if (estado.value === 'recusada') return '';
  if (porBusca.value) return t(`${J}.BUSCA_RECUSADA`);
  return janela.value?.subtitulo || '';
});

const tituloDaJanela = computed(() => {
  if (estado.value === 'recusada') {
    return t(`${J}.TITULO_COBRANCA`, { nome: props.nome });
  }
  return (
    janela.value?.titulo ||
    t(parar.value ? `${J}.TITULO_PARAR` : `${J}.TITULO_ACEITAR`, {
      nome: props.nome,
    })
  );
});

const erroTitulo = computed(() => {
  if (falha.value === 'sem_resposta') return t(`${J}.SEM_RESPOSTA_TITULO`);
  return t(parar.value ? `${J}.ERRO_PARAR_TITULO` : `${J}.ERRO_ACEITAR_TITULO`);
});

// O que continua igual (só quando o servidor confirmou), e se ainda vamos tentar sozinhos.
const erroGarantia = computed(() => {
  let garantia = t(`${J}.ERRO_PARAR`, { nome: props.nome });
  if (falha.value === 'sem_resposta') {
    garantia = t(`${J}.SEM_RESPOSTA`);
  } else if (!parar.value) {
    garantia =
      situacao.value === SITUACAO.PAUSADO
        ? t(`${J}.ERRO_ACEITAR_PAUSADO`, { nome: props.nome })
        : t(`${J}.ERRO_ACEITAR`, { nome: props.nome });
  }
  const depois = vaiTentar.value ? t(`${J}.TENTANDO`) : t(`${J}.ESGOTOU`);
  return `${garantia} ${depois}`;
});

defineExpose({ abrir, fechar });
</script>

<template>
  <Dialog
    ref="dialogo"
    type="alert"
    width="md"
    mobile-margin
    overflow-y-auto
    :title="tituloDaJanela"
    :description="descricao"
    :close-on-outside-click="!guardando"
    :disable-close="guardando"
    @close="aoFechar"
  >
    <p
      v-if="estado === 'carregando'"
      data-janela-carregando
      role="status"
      class="flex items-center gap-2 m-0 text-sm text-n-slate-11"
    >
      <span
        class="i-lucide-loader-circle size-4 animate-spin"
        aria-hidden="true"
      />
      {{ t(`${J}.CARREGANDO`) }}
    </p>
    <AgenteErro
      v-else-if="estado === 'nao_abriu'"
      data-janela-nao-abriu
      tom="ambar"
      :titulo="t(`${J}.NAO_ABRIU_TITULO`)"
      :garantia="t(`${J}.NAO_ABRIU`)"
    />
    <template v-else>
      <p
        v-if="aviso && estado !== 'recusada'"
        ref="avisoMudou"
        data-janela-mudou
        role="alert"
        tabindex="-1"
        class="flex items-start gap-2 p-3 m-0 text-sm rounded-xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6 text-n-slate-12"
      >
        <span
          class="i-lucide-refresh-cw mt-0.5 size-4 shrink-0 text-n-amber-11"
          aria-hidden="true"
        />
        {{ aviso }}
      </p>
      <p
        v-if="porBusca && janela?.subtitulo && estado !== 'recusada'"
        data-janela-subtitulo
        class="m-0 text-sm text-n-slate-11"
      >
        {{ janela.subtitulo }}
      </p>
      <ul
        v-if="janela && estado !== 'recusada'"
        data-janela-itens
        class="flex flex-col gap-4 p-0 m-0 list-none"
      >
        <li
          v-for="(item, indice) in janela.itens"
          :key="indice"
          class="flex gap-3 text-sm text-n-slate-11"
        >
          <span
            v-if="ICONES[item.icone]"
            :class="ICONES[item.icone]"
            class="mt-0.5 size-5 shrink-0 text-n-slate-11"
            aria-hidden="true"
          />
          <span class="flex flex-col gap-0.5">
            <strong class="text-sm font-medium text-n-slate-12">
              {{ item.titulo }}
            </strong>
            {{ item.texto }}
          </span>
        </li>
      </ul>
      <AgenteErro
        v-if="estado === 'falhou'"
        data-janela-falhou
        :tom="vaiTentar || falha === 'sem_resposta' ? 'ambar' : undefined"
        :titulo="erroTitulo"
        :garantia="erroGarantia"
      />
      <AgenteErro
        v-else-if="estado === 'recusada'"
        data-janela-recusada
        tom="ambar"
        :titulo="
          semPapel
            ? t(`${J}.SEM_PAPEL_TITULO`)
            : aviso || t(`${J}.MUDOU_TITULO`)
        "
        :garantia="semPapel ? aviso : ''"
      />
      <p
        v-else-if="janela"
        data-janela-registro
        class="m-0 text-xs text-n-slate-11"
      >
        {{ janela.registro }}
      </p>
    </template>
    <template #footer>
      <!-- #3896: no celular, um botão por linha na largura toda (o rótulo não quebra); da tela média em diante, lado a lado. -->
      <div data-botoes class="flex flex-col w-full gap-3 sm:flex-row">
        <AgenteBotao
          data-janela-fechar
          class="w-full text-center sm:flex-1"
          variante="contorno"
          :desabilitado="guardando"
          @click="fechar"
        >
          {{
            ['recusada', 'nao_abriu', 'falhou'].includes(estado)
              ? t(`${J}.FECHAR`)
              : parar
                ? t(`${J}.NAO_PARAR`)
                : t(`${J}.AGORA_NAO`)
          }}
        </AgenteBotao>
        <AgenteBotao
          v-if="janela && ['pronta', 'guardando', 'falhou'].includes(estado)"
          data-janela-confirmar
          class="w-full text-center sm:flex-1"
          :variante="parar ? 'perigo' : 'primario'"
          :carregando="guardando || vaiTentar"
          :rotulo-carregando="
            vaiTentar
              ? t(`${J}.TENTANDO_BOTAO`)
              : t(parar ? `${J}.PARANDO` : `${J}.GUARDANDO`)
          "
          @click="confirmarAgora"
        >
          {{ janela.botao }}
        </AgenteBotao>
        <AgenteBotao
          v-else-if="estado === 'nao_abriu'"
          ref="botaoTentar"
          data-janela-tentar
          class="w-full text-center sm:flex-1"
          @click="carregar()"
        >
          {{ t(`${J}.TENTAR_DE_NOVO`) }}
        </AgenteBotao>
      </div>
    </template>
  </Dialog>
</template>
