<script setup>
// #2084/#2085 — a escolha "Este contato é", a frase do que ela faz e a pergunta de
// arquivar o card aberto. Usada no painel da conversa e na página do contato.
// Interessado (padrão) segue o funil; Parceiro do mercado e Não é negócio não viram card
// sozinhos e ficam fora dos Números. Card à mão continua possível. Muda quem a tela deixa
// (podeEditar) e o servidor também (dados.podeEditar, editar o contato).
//
// #4009 — com a chave de pessoa próxima: a opção, a frase conforme quem marcou e com quem está a `conversa` (só o painel
// tem uma), quem marcou e quando, e a falha ao marcar dita aqui mesmo, com "Tentar de novo".
//
// Sem acesso (401/403) ou com a chave desligada no servidor (404), a parte some: o
// pai esconde o título pelo evento `estado`.
import { computed, nextTick, onBeforeUnmount, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { fusoDaConta } from 'dashboard/helper/fusoDaConta';
import { emitter } from 'shared/helpers/mitt';
import Button from 'dashboard/components-next/button/Button.vue';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import EsqueletoOuErro from 'dashboard/components-next/painel-do-contato/EsqueletoOuErro.vue';
import {
  ESTADO,
  useParteDoPainel,
} from 'dashboard/components-next/painel-do-contato/useParteDoPainel';
import {
  dataDoDia,
  idiomaDoPainel,
} from 'dashboard/components-next/conversa-canal/dataDaConversa';
import { esperandoAEquipe } from 'dashboard/components-next/conversa-canal/atribuir/quemEstaComAConversa';
import {
  RELACAO,
  RELACAO_MUDOU,
  chaveDoTexto,
  foraDoFunil,
  ler,
  marcaDoContato,
  relacoesDaConta,
} from './relacaoDoContato';
import {
  comNinguem,
  comUmaPessoa,
  quemRespondeSemAgente,
  temAgente,
} from './quemAtende';
import { useGravarRelacao } from './useGravarRelacao';
import { useProximaLigada } from './useProximaLigada';

const props = defineProps({
  contactId: { type: [Number, String], required: true },
  podeEditar: { type: Boolean, default: false },
  // A conversa aberta, no painel; na página do contato não há uma.
  conversa: { type: Object, default: null },
});

const emit = defineEmits(['estado']);

const { t, locale } = useI18n();
const idDoEfeito = useId();
const eu = useMapGetter('getCurrentUser');
const contaId = useMapGetter('getCurrentAccountId');
const contaPorId = useMapGetter('accounts/getAccount');
const contatoPorId = useMapGetter('contacts/getContact');
const proximaLigada = useProximaLigada();
const gravar = useGravarRelacao(idDoEfeito);

const rotulo = relacao => t(chaveDoTexto(relacao, 'ROTULO'));

const opcoes = computed(() =>
  relacoesDaConta(proximaLigada.value).map(relacao => ({
    value: relacao,
    label: rotulo(relacao),
    // Com "Pessoa próxima" na lista, "pessoal" deixa de ser "Não é negócio".
    hint:
      proximaLigada.value && relacao === RELACAO.NAO_E_NEGOCIO
        ? t('PAINEL_DO_CONTATO.RELACAO.OPCOES.NAO_E_NEGOCIO.DICA_COM_PROXIMA')
        : t(chaveDoTexto(relacao, 'DICA')),
  }))
);

const SOME = [401, 403, 404];
const buscar = async contactId => {
  try {
    return await ler(contactId);
  } catch (erro) {
    if (!SOME.includes(erro?.response?.status)) throw erro;
    throw Object.assign(new Error('sem acesso'), { response: { status: 403 } });
  }
};

const { estado, dados, carregar } = useParteDoPainel(buscar, () => true);
watch(estado, novo => emit('estado', novo), { immediate: true });

const escolhida = ref(RELACAO.INTERESSADO);
watch(dados, novos => {
  if (novos) escolhida.value = novos.relacao;
});

const editavel = computed(
  () => props.podeEditar && Boolean(dados.value?.podeEditar)
);

// Com uma pessoa na conversa, ou com ninguém numa caixa sem agente, não há frase: "Quem cuida", logo acima, já diz. Com a
// IA (ou sem conversa aberta), para quem vai a conversa pessoal: quem marcou.
const marcadaPor = computed(() => dados.value?.marcadaPor);
const fuiEu = computed(
  () => Boolean(marcadaPor.value) && marcadaPor.value.id === eu.value?.id
);
const efeitoDaProxima = () => {
  if (comUmaPessoa(props.conversa)) return '';
  if (!temAgente(dados.value.caixasComAgente, props.conversa))
    return comNinguem(props.conversa)
      ? ''
      : t(...quemRespondeSemAgente(marcadaPor.value, eu.value?.id));
  if (esperandoAEquipe(props.conversa))
    return t('PAINEL_DO_CONTATO.RELACAO.PROXIMA.EFEITO.ESPERA');
  if (!marcadaPor.value)
    return t('PAINEL_DO_CONTATO.RELACAO.PROXIMA.EFEITO.SAIU');
  if (fuiEu.value) return t('PAINEL_DO_CONTATO.RELACAO.PROXIMA.EFEITO.VOCE');
  return t('PAINEL_DO_CONTATO.RELACAO.PROXIMA.EFEITO.COLEGA', {
    quem: marcadaPor.value.name,
  });
};
const efeito = computed(() => {
  if (dados.value?.relacao === RELACAO.PROXIMA) return efeitoDaProxima();
  return foraDoFunil(dados.value?.relacao)
    ? t('PAINEL_DO_CONTATO.RELACAO.EFEITO.FORA')
    : t('PAINEL_DO_CONTATO.RELACAO.EFEITO.INTERESSADO');
});

const marcado = computed(() => {
  if (!dados.value?.marcadaEm) return '';
  const data = dataDoDia(
    dados.value.marcadaEm,
    fusoDaConta(contaPorId.value(contaId.value) || {}),
    idiomaDoPainel(locale.value)
  );
  if (!marcadaPor.value)
    return t('PAINEL_DO_CONTATO.RELACAO.MARCADO.SAIU', { data });
  if (fuiEu.value) return t('PAINEL_DO_CONTATO.RELACAO.MARCADO.VOCE', { data });
  return t('PAINEL_DO_CONTATO.RELACAO.MARCADO.POR', {
    quem: marcadaPor.value.name,
    data,
  });
});

const aviso = (relacao, { cardsArquivados, cardsNaoArquivados }) =>
  [
    t('PAINEL_DO_CONTATO.RELACAO.SALVO', { relacao: rotulo(relacao) }),
    cardsArquivados &&
      t(
        'PAINEL_DO_CONTATO.RELACAO.ARQUIVADOS',
        { count: cardsArquivados },
        cardsArquivados
      ),
    cardsNaoArquivados &&
      t(
        'PAINEL_DO_CONTATO.RELACAO.NAO_ARQUIVADOS',
        { count: cardsNaoArquivados },
        cardsNaoArquivados
      ),
  ]
    .filter(Boolean)
    .join(' ');

// O contato é o da escolha: se a tela trocar de contato no meio, o aviso e a
// releitura não valem para o outro.
const salvando = ref(false);
const raiz = ref(null);
// O seletor fica desligado durante a gravação e perde o foco: ele volta, a não ser que a pessoa já esteja em outro lugar.
const devolverOFoco = async () => {
  await nextTick();
  if (document.activeElement && document.activeElement !== document.body)
    return;
  raiz.value
    ?.querySelector('[role="combobox"]')
    ?.focus({ preventScroll: true });
};
// A relação mudou durante a gravação: confere quando ela termina.
let mudouAoSalvar = false;
// O pedido de "Pessoa próxima" falhou, para o "Tentar de novo".
const falhou = ref(false);
const salvar = async (contactId, relacao, arquivarCards) => {
  salvando.value = true;
  falhou.value = false;
  try {
    const resposta = await gravar(contactId, relacao, { arquivarCards });
    if (contactId !== props.contactId) return;
    await carregar(contactId);
    useAlert(aviso(relacao, resposta));
  } catch {
    if (contactId !== props.contactId) return;
    escolhida.value = dados.value?.relacao || RELACAO.INTERESSADO;
    if (relacao === RELACAO.PROXIMA) falhou.value = true;
    else useAlert(t('PAINEL_DO_CONTATO.RELACAO.ERRO'));
  } finally {
    salvando.value = false;
    if (contactId === props.contactId) devolverOFoco();
  }
};

const tentarDeNovo = () => salvar(props.contactId, RELACAO.PROXIMA, false);

// Ao tirar do funil um contato Interessado com card aberto, pergunta antes:
// arquivar ou deixar. Entre Parceiro e Não é negócio não pergunta de novo.
const pergunta = ref(null);
const cardsAbertos = computed(() => dados.value?.cardsAbertos || 0);
// O contato e a relação da pergunta aberta; null: nada esperando resposta.
const pendente = ref(null);
// "Pessoa próxima" não pergunta: marca direto, com o card aberto, como a faixa da conversa. Quem sai dela para
// Parceiro ou Não é negócio ainda não respondeu sobre o card.
const perguntaDoCard = relacao =>
  [RELACAO.PARCEIRO, RELACAO.NAO_E_NEGOCIO].includes(relacao);

const aoEscolher = () => {
  const relacao = escolhida.value;
  const saiDoFunil =
    perguntaDoCard(relacao) && !perguntaDoCard(dados.value?.relacao);
  if (saiDoFunil && cardsAbertos.value > 0) {
    pendente.value = { contactId: props.contactId, relacao };
    pergunta.value?.open();
    return;
  }
  salvar(props.contactId, relacao, false);
};

const responder = arquivarCards => {
  const resposta = pendente.value;
  if (!resposta) return;
  pendente.value = null;
  salvar(resposta.contactId, resposta.relacao, arquivarCards);
};
const arquivar = () => {
  responder(true);
  pergunta.value?.close();
};
// "Deixar", Esc ou tocar fora: muda a escolha e o card continua aberto.
const deixar = () => responder(false);
// A pergunta aberta some sem gravar nada.
const largarPergunta = () => {
  if (!pendente.value) return;
  pendente.value = null;
  pergunta.value?.close();
};

// Outra parte da tela (a pergunta na conversa) ou outra pessoa da equipe mudou a relação: lê de novo.
// Vale também com a primeira leitura a caminho: a resposta velha é descartada (useParteDoPainel).
const lerDeNovo = () => {
  if (salvando.value) {
    mudouAoSalvar = true;
    return;
  }
  falhou.value = false;
  largarPergunta();
  carregar(props.contactId);
};
const aoMudarFora = ({ contactId, origem }) => {
  if (origem !== idDoEfeito && contactId === props.contactId) lerDeNovo();
};
emitter.on(RELACAO_MUDOU, aoMudarFora);
onBeforeUnmount(() => emitter.off(RELACAO_MUDOU, aoMudarFora));
const marca = computed(() =>
  marcaDoContato(contatoPorId.value(props.contactId))
);
const marcaLida = computed(() =>
  marcaDoContato({
    relacao: dados.value?.relacao,
    relacao_marcada_em: dados.value?.marcadaEm,
  })
);
// O contato chegou ao store com a primeira leitura a caminho: ela é conferida quando chegar.
let conferirAoLer = false;
watch(marca, (nova, antes) => {
  if (!nova) return;
  if (!dados.value && !antes) conferirAoLer = true;
  else if (nova !== marcaLida.value) lerDeNovo();
});
watch(dados, novos => {
  if (!novos || !conferirAoLer) return;
  conferirAoLer = false;
  if (marca.value !== marcaLida.value) lerDeNovo();
});
watch(salvando, agora => {
  if (agora || !mudouAoSalvar) return;
  mudouAoSalvar = false;
  // O que mudou era a própria gravação, já lida: nada a fazer.
  if (marca.value !== marcaLida.value) lerDeNovo();
});

watch(
  () => props.contactId,
  contactId => {
    falhou.value = false;
    largarPergunta();
    carregar(contactId);
  },
  { immediate: true }
);
</script>

<template>
  <div ref="raiz" class="flex flex-col gap-1" data-test-id="escolha-da-relacao">
    <EsqueletoOuErro
      v-if="!dados && estado !== ESTADO.PRONTO"
      :estado="estado"
      :linhas="1"
      @tentar="carregar(contactId)"
    />
    <template v-else-if="dados">
      <ChoiceSelect
        v-if="editavel"
        v-model="escolhida"
        :options="opcoes"
        :aria-label="t('PAINEL_DO_CONTATO.RELACAO.TITULO')"
        :aria-describedby="efeito ? idDoEfeito : undefined"
        :disabled="salvando"
        @change="aoEscolher"
      />
      <p v-else class="m-0 text-sm font-medium text-n-slate-12">
        {{ rotulo(dados.relacao) }}
      </p>
      <div v-if="falhou" class="flex flex-col items-start">
        <p
          role="alert"
          class="m-0 flex items-start gap-2 text-sm font-medium text-n-ruby-11"
          data-test-id="erro-da-relacao"
        >
          <span
            class="i-lucide-circle-alert mt-0.5 size-4 shrink-0"
            aria-hidden="true"
          />
          {{ t('PAINEL_DO_CONTATO.RELACAO.PROXIMA.ERRO') }}
        </p>
        <Button
          variant="link"
          class="min-h-11"
          :label="t('PAINEL_DO_CONTATO.TENTAR_DE_NOVO')"
          data-test-id="tentar-de-novo"
          @click="tentarDeNovo"
        >
          <template #icon>
            <span
              class="i-lucide-refresh-cw size-4 shrink-0"
              aria-hidden="true"
            />
          </template>
        </Button>
      </div>
      <p
        v-if="efeito"
        :id="idDoEfeito"
        class="m-0 text-sm text-n-slate-11"
        data-test-id="efeito-da-relacao"
      >
        {{ efeito }}
      </p>
      <p
        v-if="marcado"
        class="m-0 mt-1 flex items-start gap-2 text-sm text-n-slate-11"
        data-test-id="quem-marcou"
      >
        <span
          class="i-lucide-user-round mt-0.5 size-4 shrink-0"
          aria-hidden="true"
        />
        {{ marcado }}
      </p>
    </template>
    <Dialog
      ref="pergunta"
      type="edit"
      :title="
        t(
          'PAINEL_DO_CONTATO.RELACAO.ARQUIVAR.TITULO',
          { count: cardsAbertos },
          cardsAbertos
        )
      "
      :description="t('PAINEL_DO_CONTATO.RELACAO.ARQUIVAR.TEXTO')"
      :confirm-button-label="t('PAINEL_DO_CONTATO.RELACAO.ARQUIVAR.SIM')"
      :cancel-button-label="t('PAINEL_DO_CONTATO.RELACAO.ARQUIVAR.NAO')"
      @confirm="arquivar"
      @close="deixar"
    />
  </div>
</template>
