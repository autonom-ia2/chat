<script setup>
// #3669 (telas 20, 28 e 29) — as ligações do WhatsApp oficial (Calling da Meta) no desenho da tela nova do canal. Mesma
// lógica do WhatsappCallingPage: uma chave pede à Meta; enquanto ela responde, a chave fica travada e a tela diz que está
// pedindo; se a Meta recusar, diz o que fazer. A mensagem de erro do servidor não aparece (pode vir técnica e em inglês).
// #3761: o servidor guarda a resposta da Meta (`calling_request`), e a tela a mostra em qualquer visita: a frase que a
// Meta escreve para a pessoa, ou, quando é passageira, a hora em que o servidor pede de novo sozinho (sem "Pedir de
// novo"). As outras chaves salvam na hora, como no resto do canal.
// Desligar a de cima pede confirmação e oferece só pausar as que chegam.
import { computed, onBeforeUnmount, onMounted, ref, toRef, watch } from 'vue';
import { useStore } from 'vuex';
import { useI18n } from 'vue-i18n';
import InboxesAPI from 'dashboard/api/inboxes';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import AvisoDaJornada from '../../canais/conectar/AvisoDaJornada.vue';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import PedirAjudaAEquipe from '../../canais/conectar/PedirAjudaAEquipe.vue';
import ChaveDaParte from '../../canal/partes/ChaveDaParte.vue';
import SituacaoDoSalvar from '../../canal/partes/depois24/SituacaoDoSalvar.vue';
import BotaoAjustar from '../../canal/partes/depois24/BotaoAjustar.vue';
import FrenteDaParte from '../../canal/partes/depois24/FrenteDaParte.vue';
import SecaoDoAjuste from '../../canal/partes/depois24/SecaoDoAjuste.vue';
import { useSoPodeVerOCanal } from '../../canal/partes/depois24/soPodeVerOCanal';
import PecaAQuemMuda from '../../canal/partes/depois24/PecaAQuemMuda.vue';
import {
  useCallSettingsForm,
  sharedSavedValues,
  sharedSteps,
} from './useCallSettingsForm';

const props = defineProps({
  inbox: { type: Object, default: () => ({}) },
});
// As ligações passaram a atender (ligadas e recebendo), já salvo: quem veio da linha "Ligações" de um agente volta para
// lá (WhatsappCallingPage, #3759).
const emit = defineEmits(['ativou']);

const store = useStore();
const { t, locale } = useI18n();
// Quem só pode ver o canal (#3791): a chave de cima trava na FrenteDaParte, os ajustes ficam no resumo e nada aqui salva.
// A parte está fora do fieldset da página, então cada controle trava sozinho.
const soPodeVer = useSoPodeVerOCanal();
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tl = chave => t(`CANAL_LIGACOES.${chave}`);
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const label = chave => t(`INBOX_MGMT.CALL_SETTINGS.${chave}`);

const savedValues = () => ({
  ...sharedSavedValues(props.inbox),
  // Vazio no servidor, vale a frase padrão: o campo já mostra ela como texto de verdade, pronto para mudar.
  permissionRequestBody:
    props.inbox.provider_config?.call_permission_request_body ||
    label('CALLING_CUSTOMERS.PERMISSION_PLACEHOLDER'),
});
const buildSteps = (changed, values) => {
  const { id } = props.inbox;
  const steps = [];
  if (changed(['permissionRequestBody'])) {
    steps.push(() =>
      store.dispatch('inboxes/updateInbox', {
        id,
        formData: false,
        channel: {
          provider_config: {
            ...props.inbox.provider_config,
            call_permission_request_body:
              values.permissionRequestBody.trim() || null,
          },
        },
      })
    );
  }
  return [...steps, ...sharedSteps(id, changed, values)];
};
const { form, isSaving, changed, save } = useCallSettingsForm(
  toRef(props, 'inbox'),
  savedValues,
  buildSteps
);

// '' | 'salvando' | 'salvo' | 'erro': o pedido de permissão (salva ao sair do campo).
const situacaoDaPermissao = ref('');
// Só com tudo salvo: o pedido de permissão que não salvou (ou ainda não foi salvo) segura a pessoa na tela, senão a volta
// ao agente levaria o texto embora (Codex, 12/12).
const avisarQueAtende = () => {
  if (
    situacaoDaPermissao.value === 'erro' ||
    changed(['permissionRequestBody'])
  )
    return;
  emit('ativou');
};

// Como a caixa estava quando a pessoa chegou: a volta ao agente não depende de uma tentativa anterior (DA, 12/12).
const chegouPausada = props.inbox.inbound_calls_enabled === false;
// A Meta recusou nesta visita (422). Sem resposta dela (internet, tempo, erro nosso), é outro aviso: nada mudou.
const recusa = ref(false);
const naoPediu = ref(false);
const ligadas = ref(!!props.inbox.provider_config?.calling_enabled);
watch(
  () => props.inbox.provider_config?.calling_enabled,
  valor => {
    ligadas.value = !!valor;
    // Ligou (a pessoa ou a nova tentativa do servidor): o que esta visita viu antes não vale mais.
    if (valor) {
      recusa.value = false;
      naoPediu.value = false;
    }
  }
);

// '' | 'pedindo' | 'desligando'
const mudando = ref('');
// #3761: o último pedido guardado no servidor (status, reason, at, retry_at). Relido com a caixa.
const pedidoGuardado = ref(props.inbox.calling_request || {});
let pedidos = 0;
watch(
  () => props.inbox.calling_request,
  valor => {
    pedidoGuardado.value = valor || {};
  }
);
const naoDesligou = ref(false);

const pedir = async () => {
  if (mudando.value) return;
  recusa.value = false;
  naoPediu.value = false;
  // A resposta de antes não vale mais: a desta vez chega com a caixa relida. Uma releitura que saiu antes deste pedido
  // não a traz de volta.
  pedidoGuardado.value = {};
  pedidos += 1;
  mudando.value = 'pedindo';
  try {
    await InboxesAPI.enableWhatsappCalling(props.inbox.id);
    ligadas.value = true;
    await store.dispatch('inboxes/getItem', props.inbox.id).catch(() => {});
    if (props.inbox.inbound_calls_enabled !== false) avisarQueAtende();
  } catch (erro) {
    // Relê a caixa: traz a resposta guardada (o motivo, a nova tentativa) e, sem resposta, a Meta pode ter liberado do
    // lado dela. Sem conseguir reler, vale o que esta visita viu.
    await store.dispatch('inboxes/getItem', props.inbox.id).catch(() => {});
    if (erro?.response?.status === 422) recusa.value = true;
    else naoPediu.value = !props.inbox.provider_config?.calling_enabled;
  } finally {
    mudando.value = '';
  }
};

const confirmandoDesligar = ref(false);
// Régua de 11/12: na frente, o estado e a chave; as que chegam, gravar, escrever e o pedido de permissão ficam em
// "Ajustar ligações", recolhidos.
const ajustesAbertos = ref(false);
const desligar = async () => {
  if (mudando.value) return;
  confirmandoDesligar.value = false;
  naoDesligou.value = false;
  // Uma releitura que saiu antes de desligar não traz o pedido de antes de volta.
  pedidos += 1;
  mudando.value = 'desligando';
  try {
    await InboxesAPI.disableWhatsappCalling(props.inbox.id);
    ligadas.value = false;
    recusa.value = false;
    naoPediu.value = false;
    await store.dispatch('inboxes/getItem', props.inbox.id).catch(() => {});
  } catch (_) {
    naoDesligou.value = true;
  } finally {
    mudando.value = '';
  }
};

const mudarChave = valor => {
  if (valor) {
    confirmandoDesligar.value = false;
    pedir();
    return;
  }
  confirmandoDesligar.value = true;
};
// Pedindo, a chave mostra ligada: é o que a pessoa pediu.
const chaveLigada = computed(
  () => ligadas.value || mudando.value === 'pedindo'
);

// As chaves de baixo salvam na hora. Sem salvar, a chave volta ao que estava (o form é restaurado pelo servidor) e a
// tela oferece tentar de novo.
// onde: 'chegam' (cartão de cima) ou 'depois' (Depois da ligação), para o resultado aparecer junto da chave tocada.
const situacaoDasChaves = ref('');
const ondeSalvou = ref('');
const CHAVES = [
  'inboundCallsEnabled',
  'recordingEnabled',
  'transcriptionEnabled',
];
let escolha = null;
// As chaves e o pedido de permissão salvam um depois do outro: quem escreve a permissão e toca numa chave logo em
// seguida não perde o toque (o save recusa quando já há outro em curso).
let fila = Promise.resolve();
const naFila = tarefa => {
  const vez = fila.then(tarefa);
  fila = vez.catch(() => {});
  return vez;
};
const salvarChaves = async onde => {
  ondeSalvou.value = onde;
  situacaoDasChaves.value = 'salvando';
  const pedido = Object.fromEntries(
    CHAVES.map(chave => [chave, form.value[chave]])
  );
  escolha = pedido;
  const voltouAReceber =
    ligadas.value && chegouPausada && pedido.inboundCallsEnabled;
  // O texto do pedido de permissão que a pessoa está escrevendo não vai junto, nem se perde: o save troca o objeto do
  // formulário, e o que foi digitado durante o pedido ficou no objeto de antes.
  const rascunho = form.value;
  const ok = await naFila(() => {
    // Um save da permissão que terminou antes relê a caixa e troca o formulário: a escolha volta antes de salvar.
    Object.assign(form.value, pedido);
    return save({ semAviso: true, so: CHAVES });
  });
  form.value.permissionRequestBody = rascunho.permissionRequestBody;
  situacaoDasChaves.value = ok ? 'salvo' : 'erro';
  if (ok && voltouAReceber) avisarQueAtende();
  if (!ok) {
    const salvo = savedValues();
    CHAVES.forEach(chave => {
      form.value[chave] = salvo[chave];
    });
  }
};
const tentarDeNovo = () => {
  if (escolha) Object.assign(form.value, escolha);
  salvarChaves(ondeSalvou.value);
};
const mudarChegam = valor => {
  form.value.inboundCallsEnabled = valor;
  salvarChaves('chegam');
};
// Escrever depende de gravar: sem gravação, não há o que escrever.
const mudarGravar = valor => {
  form.value.recordingEnabled = valor;
  if (!valor) form.value.transcriptionEnabled = false;
  salvarChaves('depois');
};
const mudarEscrever = valor => {
  form.value.transcriptionEnabled = valor;
  salvarChaves('depois');
};
const soPausar = () => {
  confirmandoDesligar.value = false;
  mudarChegam(false);
};
// O aviso diz o que o servidor tem, não o que ainda está salvando.
const chegamNoServidor = computed(
  () => props.inbox.inbound_calls_enabled !== false
);
// #3761: a hora de agora, renovada a cada releitura, para a nova tentativa que não aconteceu não prometer uma hora que
// já passou.
const agora = ref(Date.now());
// Passados 10 min da hora marcada sem nova resposta, a tentativa se perdeu: a tela volta a oferecer "Pedir de novo".
const ESPERA_VENCIDA = 10 * 60 * 1000;
// Desligadas e nada em curso, o que a Meta respondeu ao último pedido:
// 'esperando' (passageiro: o servidor pede de novo sozinho), 'recusou', 'falhou' (algo do nosso lado), 'naoPediu' (sem
// resposta) ou '' (ninguém pediu).
const resposta = computed(() => {
  if (ligadas.value || mudando.value) return '';
  const { status, retry_at: retryAt } = pedidoGuardado.value || {};
  const passageiro = status === 'refused' || status === 'no_answer';
  if (
    passageiro &&
    retryAt &&
    Date.parse(retryAt) + ESPERA_VENCIDA > agora.value
  )
    return 'esperando';
  // A resposta guardada vale mais que o que esta visita viu: o 422 vem também da falha nossa (Codex).
  if (status === 'refused') return 'recusou';
  if (status === 'failed') return 'falhou';
  if (status === 'no_answer') return 'naoPediu';
  if (recusa.value) return 'recusou';
  if (naoPediu.value) return 'naoPediu';
  return '';
});
// A hora marcada já passou (a resposta da nova tentativa ainda não chegou): a frase fala de agora, não de uma hora.
const pedindoAgora = computed(
  () => Date.parse(pedidoGuardado.value.retry_at) <= agora.value
);
const idioma = computed(() => String(locale.value).replace('_', '-'));
const horaDaNovaTentativa = computed(() =>
  new Date(pedidoGuardado.value.retry_at).toLocaleTimeString(idioma.value, {
    hour: '2-digit',
    minute: '2-digit',
  })
);
const quandoRespondeu = computed(() =>
  new Date(pedidoGuardado.value.at).toLocaleString(idioma.value, {
    day: 'numeric',
    month: 'short',
    hour: '2-digit',
    minute: '2-digit',
  })
);
// A frase que a Meta escreve para a pessoa (nunca a técnica), só quando é desta recusa guardada.
const motivoDaRecusa = computed(() =>
  resposta.value === 'recusou' && pedidoGuardado.value.status === 'refused'
    ? pedidoGuardado.value.reason || ''
    : ''
);
// Sem resposta: guardada (o servidor já pediu de novo sozinho e desistiu) diz que já tentamos; só desta visita (sem
// conseguir reler a caixa), o aviso de antes. A falha nossa: quem só vê lê que quem cuida resolve com a equipe.
const tituloSemResposta = computed(() => {
  if (resposta.value === 'falhou') return tl('FALHOU_TITULO');
  return pedidoGuardado.value.status === 'no_answer'
    ? tl('ESPERANDO_SEM_RESPOSTA_TITULO')
    : tl('NAO_PEDIU_TITULO');
});
const textoSemResposta = computed(() => {
  if (resposta.value === 'falhou')
    return soPodeVer.value ? tl('FALHOU_SO_VER') : tl('FALHOU_TEXTO');
  if (soPodeVer.value) return '';
  return pedidoGuardado.value.status === 'no_answer'
    ? tl('JA_PEDIMOS_TEXTO')
    : tl('NAO_PEDIU');
});
// Desligadas e nada em curso (pedindo, uma resposta da Meta): no lugar do aviso azul de antes, quem muda lê o que
// acontece ao ligar numa linha da frente; quem só vê, o aviso com a quem pedir (#3774).
const precisaLiberar = computed(
  () => !ligadas.value && !mudando.value && !resposta.value
);
// A palavra ao lado da chave travada: pausadas, diz que estão pausadas. Pedindo, a chave em espera já diz (#3774).
// #3761: esperando a nova tentativa do servidor, a chave trava e diz "Aguardando": tocar nela pediria por cima.
const palavraDaChave = computed(() => {
  if (resposta.value === 'esperando') return tl('AGUARDANDO');
  return ligadas.value && !chegamNoServidor.value ? tl('PAUSADO') : '';
});
// #3759: a porta oficial fora do ar (o nome da agente que atende a caixa, ou nada). Relido ao abrir a aba e a cada
// minuto enquanto ela está aberta: o aviso aparece quando a porta cai e some quando ela volta, sem F5. Só este dado:
// trocar a caixa da loja refaria o formulário e levaria o texto que a pessoa está escrevendo.
// #3761: junto, o pedido guardado. Quando a nova tentativa do servidor libera, a caixa da loja é relida para a chave
// ligar sem F5: desligadas, os ajustes (e o texto que a pessoa escreve) não estão na tela.
const agenteSemPorta = ref(props.inbox.porta_fora || null);
const portaFora = computed(
  () => ligadas.value && chegamNoServidor.value && agenteSemPorta.value
);
const RELER_A_PORTA = 60000;
let relendo = null;
const relerAPorta = () => {
  // Saiu durante um pedido ou um desligar: o pedido que ela traz é o de antes, e fica de fora (Codex).
  const vez = mudando.value ? -1 : pedidos;
  return InboxesAPI.show(props.inbox.id)
    .then(({ data }) => {
      agenteSemPorta.value = data.porta_fora || null;
      agora.value = Date.now();
      if (mudando.value || vez !== pedidos) return;
      const antes = pedidoGuardado.value.status;
      pedidoGuardado.value = data.calling_request || {};
      // Só na passagem para liberado: quem não é administrador não recebe o provider_config, e a chave nunca liga
      // por ele; reler a cada minuto não mudaria nada.
      if (
        data.calling_request?.status === 'enabled' &&
        antes !== 'enabled' &&
        !ligadas.value
      )
        store.dispatch('inboxes/getItem', props.inbox.id).catch(() => {});
    })
    .catch(() => {});
};
onMounted(() => {
  relerAPorta();
  relendo = setInterval(relerAPorta, RELER_A_PORTA);
});
onBeforeUnmount(() => clearInterval(relendo));
// O pedido de permissão salva ao sair do campo, como as chaves salvam ao tocar.
const salvarPermissao = async () => {
  if (!changed(['permissionRequestBody'])) return;
  situacaoDaPermissao.value = 'salvando';
  const texto = form.value.permissionRequestBody;
  const { ok, continuou } = await naFila(async () => {
    form.value.permissionRequestBody = texto;
    if (!changed(['permissionRequestBody'])) return { ok: true };
    // Quem volta ao campo e continua escrevendo enquanto salva não perde o que escreveu: o save relê a caixa e troca o
    // formulário, e o que foi digitado durante o pedido ficou no objeto de antes. Ele vai no próximo sair do campo.
    const rascunho = form.value;
    const salvou = await save({
      semAviso: true,
      so: ['permissionRequestBody'],
    });
    const escrito = rascunho.permissionRequestBody;
    if (escrito === texto) return { ok: salvou };
    form.value.permissionRequestBody = escrito;
    return { ok: salvou, continuou: true };
  });
  if (continuou) situacaoDaPermissao.value = ok ? '' : 'erro';
  else situacaoDaPermissao.value = ok ? 'salvo' : 'erro';
};
// As chaves travam só enquanto elas mesmas salvam; a permissão salvando não segura o toque, que entra na fila.
const chavesSalvando = computed(() => situacaoDasChaves.value === 'salvando');
const resumoDosAjustes = computed(() => {
  if (!form.value.recordingEnabled) return tl('RESUMO_SEM_GRAVAR');
  return form.value.transcriptionEnabled
    ? tl('RESUMO_GRAVA_E_ESCREVE')
    : tl('RESUMO_GRAVA');
});
</script>

<template>
  <div data-ligacoes-meta class="flex flex-col gap-4">
    <!-- #3759: a porta oficial fora do ar. Nada para a pessoa fazer: as ligações tocam para a equipe e voltam sozinhas. -->
    <AvisoDaJornada
      v-if="portaFora"
      data-porta-fora
      tom="ambar"
      icone="i-lucide-phone-forwarded"
      :titulo="tl('PORTA_FORA_TITULO')"
      :texto="t('CANAL_LIGACOES.PORTA_FORA_TEXTO', { nome: agenteSemPorta })"
    />
    <FrenteDaParte
      id="meta-ligacoes"
      marca="chave-meta"
      icone="i-lucide-phone"
      :titulo="tl('RECEBER_TITULO')"
      :texto="
        !ligadas
          ? tl('RECEBER_APOIO')
          : chegamNoServidor
            ? tl('PRONTO_TITULO')
            : tl('PAUSADAS_ESTADO')
      "
      :apoio="precisaLiberar && !soPodeVer ? tl('RECEBER_AO_LIGAR') : ''"
      :ligada="chaveLigada"
      :ativa="chaveLigada && (!ligadas || chegamNoServidor)"
      :travada="Boolean(mudando) || resposta === 'esperando'"
      :esperando="mudando === 'pedindo'"
      :palavra="palavraDaChave"
      :palavra-no-celular="resposta !== 'esperando'"
      @update:ligada="mudarChave"
    >
      <AvisoDaJornada
        v-if="confirmandoDesligar"
        data-meta-confirmar-desligar
        tom="ambar"
        alerta
        :titulo="tl('DESLIGAR_PERGUNTA')"
        :texto="tl('DESLIGAR_TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            data-so-pausar-meta
            icone="i-lucide-circle-pause"
            :rotulo="tl('SO_PAUSAR')"
            @click="soPausar"
          />
          <BotaoDaJornada
            data-desligar-meta
            secundario
            :rotulo="tl('DESLIGAR_CONFIRMAR')"
            @click="desligar"
          />
          <BotaoDaJornada
            secundario
            :rotulo="tl('DESLIGAR_CANCELAR')"
            @click="confirmandoDesligar = false"
          />
        </template>
      </AvisoDaJornada>
      <AvisoDaJornada
        v-else-if="mudando === 'pedindo'"
        data-meta-pedindo
        tom="azul"
        girando
        :titulo="tl('PEDINDO_TITULO')"
        :texto="tl('PEDINDO_TEXTO')"
      />
      <!-- #3761: passageiro (a Meta pediu um tempo ou não respondeu): o servidor pede de novo sozinho, na hora dita. Nada
           para a pessoa fazer, então nenhum botão. -->
      <AvisoDaJornada
        v-else-if="resposta === 'esperando'"
        data-meta-esperando
        tom="azul"
        icone="i-lucide-clock-3"
        :titulo="
          pedidoGuardado.status === 'refused'
            ? tl('ESPERANDO_RECUSA_TITULO')
            : tl('ESPERANDO_SEM_RESPOSTA_TITULO')
        "
        :texto="
          pedindoAgora
            ? tl('ESPERANDO_AGORA_TEXTO')
            : t('CANAL_LIGACOES.ESPERANDO_TEXTO', { hora: horaDaNovaTentativa })
        "
      />
      <AvisoDaJornada
        v-else-if="resposta === 'recusou'"
        data-meta-recusou
        tom="ambar"
        alerta
        :titulo="tl('RECUSOU_TITULO')"
        :texto="tl('RECUSOU_SEM_MOTIVO')"
      >
        <!-- #3774: a frase fala "WhatsApp"; o nome do lugar na Meta aparece só aqui, num rótulo à parte. Depois, o que
             fazer. Dentro do alerta, para o leitor de tela anunciar o caminho junto (Codex). -->
        <template #anunciado>
          <p
            v-if="!soPodeVer"
            data-meta-recusou-onde
            class="flex items-start gap-2 m-0 text-sm text-n-slate-11 text-pretty"
          >
            <span
              class="i-lucide-map-pin size-4 shrink-0 mt-0.5"
              aria-hidden="true"
            />
            {{ tl('RECUSOU_ONDE') }}
          </p>
          <!-- #3761: a frase que a Meta escreveu para a pessoa, com a data, porque pode ser de outra visita. Recolhida,
               abaixo da nossa frase simples: a da Meta pode vir técnica (DA). Quem precisa dela abre com um toque. -->
          <details
            v-if="motivoDaRecusa"
            data-meta-recusou-motivo
            class="text-sm group text-n-slate-11"
          >
            <summary
              class="flex items-center gap-1.5 cursor-pointer rounded-lg min-h-11 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            >
              <span
                class="i-lucide-message-square-quote size-4 shrink-0"
                aria-hidden="true"
              />
              {{
                t('CANAL_LIGACOES.RECUSOU_VER_RESPOSTA', {
                  quando: quandoRespondeu,
                })
              }}
              <span
                class="i-lucide-chevron-down size-4 shrink-0 transition-transform group-open:rotate-180"
                aria-hidden="true"
              />
            </summary>
            <blockquote
              class="mt-1 mb-0 leading-relaxed ps-3 border-s-2 border-n-amber-7 text-pretty break-words"
            >
              {{ motivoDaRecusa }}
            </blockquote>
          </details>
          <p
            v-if="!soPodeVer"
            data-meta-recusou-o-que-fazer
            class="m-0 text-base leading-relaxed text-n-slate-12"
          >
            {{ tl('RECUSOU_O_QUE_FAZER') }}
          </p>
        </template>
        <PecaAQuemMuda
          v-if="soPodeVer"
          chave="LIBERAR_LIGACOES"
          ajuda="CANAL_LIGACOES.AJUDA"
          :caixa="inbox"
        />
        <template v-if="!soPodeVer" #acoes>
          <BotaoDaJornada
            data-pedir-de-novo
            icone="i-lucide-refresh-cw"
            :rotulo="tl('PEDIR_DE_NOVO')"
            @click="pedir"
          />
          <PedirAjudaAEquipe
            motivo="META_RECUSOU"
            prefixo="CANAL_LIGACOES.AJUDA"
            :caixa="inbox"
            oficial
          />
        </template>
      </AvisoDaJornada>
      <AvisoDaJornada
        v-else-if="resposta === 'naoPediu' || resposta === 'falhou'"
        :data-meta-nao-pediu="resposta === 'naoPediu' || undefined"
        :data-meta-falhou="resposta === 'falhou' || undefined"
        tom="ambar"
        alerta
        :titulo="tituloSemResposta"
        :texto="textoSemResposta"
      >
        <PecaAQuemMuda
          v-if="soPodeVer"
          chave="LIBERAR_LIGACOES"
          ajuda="CANAL_LIGACOES.AJUDA"
          :caixa="inbox"
        />
        <!-- #3761: a falha é nossa (o pedido nem saiu): a ajuda da equipe é a ação principal, e pedir de novo fica
             em segundo plano (DA). -->
        <template v-if="!soPodeVer && resposta === 'falhou'" #acoes>
          <PedirAjudaAEquipe
            motivo="FALHOU"
            prefixo="CANAL_LIGACOES.AJUDA"
            :caixa="inbox"
            oficial
            principal
          />
          <BotaoDaJornada
            data-pedir-de-novo
            secundario
            icone="i-lucide-refresh-cw"
            :rotulo="tl('PEDIR_DE_NOVO')"
            @click="pedir"
          />
        </template>
        <template v-else-if="!soPodeVer" #acoes>
          <BotaoDaJornada
            data-pedir-de-novo
            icone="i-lucide-refresh-cw"
            :rotulo="tl('PEDIR_DE_NOVO')"
            @click="pedir"
          />
          <PedirAjudaAEquipe
            motivo="NAO_PEDIU"
            prefixo="CANAL_LIGACOES.AJUDA"
            :caixa="inbox"
            oficial
          />
        </template>
      </AvisoDaJornada>
      <!-- #3774: quem muda lê o que acontece ao ligar na própria frente (apoio); o aviso fica para quem só vê, com a
           quem pedir. -->
      <AvisoDaJornada
        v-else-if="precisaLiberar && soPodeVer"
        data-meta-info
        tom="azul"
        icone="i-lucide-info"
        :titulo="tl('META_INFO_TITULO')"
      >
        <PecaAQuemMuda
          chave="LIBERAR_LIGACOES"
          ajuda="CANAL_LIGACOES.AJUDA"
          :caixa="inbox"
        />
      </AvisoDaJornada>
      <template v-else-if="ligadas">
        <PecaAQuemMuda
          v-if="!chegamNoServidor && soPodeVer"
          chave="VOLTAR_A_TOCAR"
          ajuda="CANAL_LIGACOES.AJUDA"
          :caixa="inbox"
        />
        <BotaoDaJornada
          v-else-if="!chegamNoServidor"
          class="self-start"
          data-meta-pausadas
          data-voltar-a-tocar
          icone="i-lucide-phone-incoming"
          :rotulo="tl('VOLTAR_A_TOCAR')"
          :carregando="isSaving && ondeSalvou === 'chegam'"
          @click="mudarChegam(true)"
        />
        <SituacaoDoSalvar
          v-if="ondeSalvou === 'chegam'"
          data-meta-situacao
          :situacao="situacaoDasChaves"
          @tentar="tentarDeNovo"
        />
      </template>
      <p
        v-if="naoDesligou"
        role="alert"
        class="m-0 text-sm font-semibold text-n-ruby-11"
      >
        {{ tl('DESLIGAR_NAO_DEU') }}
      </p>

      <template v-if="ligadas && !confirmandoDesligar" #rodape>
        <BotaoAjustar
          v-model:aberto="ajustesAbertos"
          :controla="`meta-ajustes-${inbox.id}`"
          :titulo="tl('AJUSTAR')"
          :titulo-so-ver="tl('COMO_ESTAO')"
          :resumo="resumoDosAjustes"
        />
        <div
          v-show="ajustesAbertos"
          :id="`meta-ajustes-${inbox.id}`"
          data-meta-ajustes
          class="flex flex-col divide-y divide-n-weak"
        >
          <SecaoDoAjuste data-meta-depois :titulo="tl('DEPOIS_TITULO')">
            <div class="flex flex-col divide-y divide-n-weak">
              <div
                class="pb-4 grid grid-cols-[minmax(0,1fr)_auto] items-center gap-x-4"
              >
                <div class="flex flex-col gap-1">
                  <span
                    id="meta-gravar-titulo"
                    class="text-sm font-semibold text-n-slate-12"
                  >
                    {{ tl('GRAVAR') }}
                  </span>
                  <span id="meta-gravar-texto" class="text-sm text-n-slate-11">
                    {{ tl('GRAVAR_TEXTO') }}
                  </span>
                </div>
                <ChaveDaParte
                  class="-my-1"
                  data-chave-gravar
                  :ligada="form.recordingEnabled"
                  rotulo-id="meta-gravar-titulo"
                  texto-id="meta-gravar-texto"
                  :travada="chavesSalvando || soPodeVer"
                  @update:ligada="mudarGravar"
                />
              </div>
              <div
                class="pt-4 grid grid-cols-[minmax(0,1fr)_auto] items-center gap-x-4"
              >
                <div class="flex flex-col gap-1">
                  <span
                    id="meta-escrever-titulo"
                    class="text-sm font-semibold text-n-slate-12"
                  >
                    {{ tl('ESCREVER') }}
                  </span>
                  <span
                    id="meta-escrever-texto"
                    class="text-sm text-n-slate-11"
                  >
                    {{
                      form.recordingEnabled
                        ? tl('ESCREVER_TEXTO')
                        : tl('ESCREVER_PRECISA_GRAVAR')
                    }}
                  </span>
                </div>
                <ChaveDaParte
                  class="-my-1"
                  data-chave-escrever
                  :ligada="form.transcriptionEnabled"
                  rotulo-id="meta-escrever-titulo"
                  texto-id="meta-escrever-texto"
                  :travada="
                    !form.recordingEnabled || chavesSalvando || soPodeVer
                  "
                  @update:ligada="mudarEscrever"
                />
              </div>
            </div>
            <SituacaoDoSalvar
              v-if="ondeSalvou === 'depois'"
              data-meta-situacao
              :situacao="situacaoDasChaves"
              @tentar="tentarDeNovo"
            />
          </SecaoDoAjuste>

          <SecaoDoAjuste
            data-meta-permissao
            :titulo="tl('PEDIR_PERMISSAO_TITULO')"
            :apoio="label('CALLING_CUSTOMERS.DESCRIPTION')"
          >
            <div class="flex flex-col gap-1.5">
              <label
                :for="`meta-permissao-${inbox.id}`"
                class="mb-0 text-sm font-semibold text-n-slate-12"
              >
                {{ label('CALLING_CUSTOMERS.PERMISSION_MESSAGE') }}
              </label>
              <TextArea
                :id="`meta-permissao-${inbox.id}`"
                v-model="form.permissionRequestBody"
                auto-height
                :disabled="soPodeVer"
                @blur="salvarPermissao"
              />
              <p class="m-0 text-sm text-n-slate-11">
                {{ tl('PERMISSAO_AJUDA') }}
              </p>
            </div>
            <SituacaoDoSalvar
              data-meta-permissao-situacao
              :situacao="situacaoDaPermissao"
              :texto-do-erro="tl('PERMISSAO_NAO_SALVOU')"
              @tentar="salvarPermissao"
            />
          </SecaoDoAjuste>
        </div>
      </template>
    </FrenteDaParte>
  </div>
</template>
