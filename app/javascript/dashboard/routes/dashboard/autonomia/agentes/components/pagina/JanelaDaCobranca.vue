<script setup>
import { computed, onBeforeUnmount, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import ContratadosAPI from 'dashboard/api/autonomia/contratados';
import AgenteBotao from '../AgenteBotao.vue';
import AgenteErro from '../AgenteErro.vue';
import { SITUACAO } from '../../utils/planoDoContratado';

// #3719 PR 2 — a confirmação antes de aceitar ou parar a cobrança do agente contratado (decisões 5 e 11). O texto é o
// do servidor (`Planos::Cobranca`), o mesmo que fica gravado com o toque: título, os itens (preço, a partir de quando
// cobra, como parar; ou até quando atende e o que acontece depois) e a linha "Vai ficar registrado".
//
// Caminhos:
// - abre buscando a janela de agora. Se ela não vale mais (outra aba já aceitou), a página se atualiza e a janela
//   fecha; se a busca falha, "Tentar de novo" no lugar, e nada mudou;
// - um toque só vale: o botão espera enquanto grava (#3719, tela "aceite-guardando");
// - o preço ou uma data mudou com a janela aberta (409): a janela nova aparece no lugar, com o aviso, para conferir;
// - recusa (403, 422): a mensagem do servidor, com "Fechar";
// - falha de rede ou do servidor: o que continua igual (nada foi cobrado) e uma nova tentativa sozinha, em 5, 15 e 30
//   segundos, enquanto a janela está aberta; o botão continua para tentar na hora.
const props = defineProps({
  agenteId: { type: [Number, String], required: true },
  nome: { type: String, required: true },
});

const emit = defineEmits(['atualizado']);

const { t } = useI18n();
const J = 'AGENTS.CONTRATADOS.PLANO.JANELA';
const ESPERAS = [5000, 15000, 30000];

const dialogo = ref(null);
const tipo = ref('aceitar');
const janela = ref(null);
const situacao = ref('');
const estado = ref('carregando');
const aviso = ref('');
const tentativas = ref(0);
let relogio = null;

const parar = computed(() => tipo.value === 'parar');

const pararRelogio = () => {
  clearTimeout(relogio);
  relogio = null;
};

const receber = payload => {
  situacao.value = payload.situacao;
  janela.value = payload.janelas?.[tipo.value] || null;
};

const carregar = async () => {
  estado.value = 'carregando';
  try {
    const { data } = await ContratadosAPI.plano(props.agenteId);
    receber(data.payload);
    if (!janela.value) {
      emit('atualizado', data.payload);
      dialogo.value?.close();
      return;
    }
    estado.value = 'pronta';
  } catch {
    estado.value = 'nao_abriu';
  }
};

const abrir = novoTipo => {
  tipo.value = novoTipo;
  janela.value = null;
  aviso.value = '';
  tentativas.value = 0;
  pararRelogio();
  dialogo.value?.open();
  carregar();
};

const fechar = () => dialogo.value?.close();

// Falha de rede ou do servidor: tenta de novo sozinha, enquanto a janela está aberta.
const vaiTentar = ref(false);

const confirmarAgora = async () => {
  if (estado.value === 'guardando' || !janela.value) return;
  pararRelogio();
  vaiTentar.value = false;
  estado.value = 'guardando';
  const enviar = parar.value ? ContratadosAPI.parar : ContratadosAPI.aceitar;
  try {
    const { data } = await enviar.call(
      ContratadosAPI,
      props.agenteId,
      janela.value.versao
    );
    estado.value = 'pronta';
    emit('atualizado', data.payload);
    fechar();
  } catch (erro) {
    const { status, data } = erro?.response || {};
    if (status === 409 && data?.payload) {
      receber(data.payload);
      emit('atualizado', data.payload);
      aviso.value = data.message || '';
      estado.value = janela.value ? 'pronta' : 'recusada';
      return;
    }
    if (status === 403 || status === 422) {
      aviso.value = data?.message || '';
      estado.value = 'recusada';
      return;
    }
    estado.value = 'falhou';
    if (tentativas.value < ESPERAS.length) {
      const espera = ESPERAS[tentativas.value];
      tentativas.value += 1;
      vaiTentar.value = true;
      relogio = setTimeout(confirmarAgora, espera);
    }
  }
};

const aoFechar = () => {
  pararRelogio();
  vaiTentar.value = false;
  estado.value = 'carregando';
};

onBeforeUnmount(pararRelogio);

const guardando = computed(() => estado.value === 'guardando');

const erroTitulo = computed(() =>
  t(parar.value ? `${J}.ERRO_PARAR_TITULO` : `${J}.ERRO_ACEITAR_TITULO`)
);

// O que continua igual, e se ainda vamos tentar sozinhos.
const erroGarantia = computed(() => {
  let garantia = t(`${J}.ERRO_PARAR`, { nome: props.nome });
  if (!parar.value) {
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
    :title="janela?.titulo || ''"
    :description="janela?.subtitulo || ''"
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
      :titulo="t(`${J}.NAO_ABRIU_TITULO`)"
      :garantia="t(`${J}.NAO_ABRIU`)"
      :acao="t(`${J}.TENTAR_DE_NOVO`)"
      @acao="carregar"
    />
    <template v-else>
      <p
        v-if="aviso && estado !== 'recusada'"
        data-janela-mudou
        role="alert"
        class="flex items-start gap-2 p-3 m-0 text-sm rounded-xl bg-n-amber-2 ring-1 ring-inset ring-n-amber-6 text-n-slate-12"
      >
        <span
          class="i-lucide-refresh-cw mt-0.5 size-4 shrink-0 text-n-amber-11"
          aria-hidden="true"
        />
        {{ aviso }}
      </p>
      <ul
        v-if="janela"
        data-janela-itens
        class="flex flex-col gap-4 p-0 m-0 list-none"
      >
        <li
          v-for="(item, indice) in janela.itens"
          :key="indice"
          class="flex flex-col gap-0.5 text-sm text-n-slate-11"
        >
          <strong class="text-base font-semibold text-n-slate-12">
            {{ item.titulo }}
          </strong>
          {{ item.texto }}
        </li>
      </ul>
      <AgenteErro
        v-if="estado === 'falhou'"
        data-janela-falhou
        :titulo="erroTitulo"
        :garantia="erroGarantia"
      />
      <AgenteErro
        v-else-if="estado === 'recusada'"
        data-janela-recusada
        tom="ambar"
        :titulo="aviso || t(`${J}.MUDOU_TITULO`)"
      />
      <p
        v-else-if="janela"
        data-janela-registro
        class="p-3 m-0 text-sm rounded-xl bg-n-alpha-1 text-n-slate-11"
      >
        {{ janela.registro }}
      </p>
    </template>
    <template #footer>
      <div data-botoes class="flex flex-wrap justify-end gap-2">
        <AgenteBotao
          data-janela-fechar
          variante="contorno"
          :desabilitado="guardando"
          @click="fechar"
        >
          {{
            ['recusada', 'nao_abriu', 'falhou'].includes(estado)
              ? t(`${J}.FECHAR`)
              : parar
                ? t(`${J}.VOLTAR`)
                : t(`${J}.AGORA_NAO`)
          }}
        </AgenteBotao>
        <AgenteBotao
          v-if="janela && ['pronta', 'guardando', 'falhou'].includes(estado)"
          data-janela-confirmar
          :variante="parar ? 'perigo' : 'primario'"
          :carregando="guardando"
          :rotulo-carregando="t(`${J}.GUARDANDO`)"
          @click="confirmarAgora"
        >
          {{ janela.botao }}
        </AgenteBotao>
      </div>
    </template>
  </Dialog>
</template>
