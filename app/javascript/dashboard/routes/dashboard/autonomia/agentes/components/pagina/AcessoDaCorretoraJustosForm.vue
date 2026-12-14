<script setup>
import { computed, nextTick, ref, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAdmin } from 'dashboard/composables/useAdmin';
import ContratadosAPI from 'dashboard/api/autonomia/contratados';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import AgenteGaveta from '../AgenteGaveta.vue';
import AgenteBotao from '../AgenteBotao.vue';
import AgenteErro from '../AgenteErro.vue';
import CampoErro from '../CampoErro.vue';
import ComissaoDaCorretora from './ComissaoDaCorretora.vue';
import { COMISSAO_DA_JUSTOS, descritorDe } from '../../constants/contratados';
import {
  caracteresDoCnpj,
  erroDoContratado,
  opcoesDaComissao,
} from '../../utils/contratado';
import { CLASSE_DO_CAMPO, anelDoCampo } from '../../utils/campo';

// #3273 (T18) — o passo 2 do Seguro Auto Justos: o ID da corretora na Justos, o CNPJ dela e a comissão (10% a 25%,
// padrão 10%). Segue o desenho aprovado do AcessoDaSeguradoraForm (a Bia): a própria gaveta, o botão do rodapé que muda
// com o estado e o caminho para o canal enquanto o agente está sendo montado (`emConfiguracao`).
// - Gravar o acesso e a comissão é só do administrador (credencial e financeiro não se delegam por função). Quem
//   gerencia sem ser administrador lê o estado, sem os campos e sem a comissão (o servidor nem a devolve).
// - O servidor nunca devolve o ID nem o CNPJ, só `login_dica` (do ID), `estado`, `motivo`, `conferido_em` e, para o
//   administrador, `comissao_percentual`. A Justos sem resposta volta 200 com `nao_conferido`/`indisponivel`.
// - Nenhum dos dois campos é senha: depois de uma recusa eles ficam escritos, para a pessoa corrigir. Saem quando o
//   acesso é conferido.
// - Dados novos recusados com um acesso já conferido: o servidor guarda o de antes, e a tela também (o aviso diz que ele
//   continua funcionando; "Cancelar" volta para ele).
// - A comissão do acesso já conferido se troca sozinha (ComissaoDaCorretora, PATCH próprio, sem chamar a Justos). A
//   comissão entra no preço da cotação: a ajuda diz isso, sem números.
const props = defineProps({
  agente: { type: Object, required: true },
  nome: { type: String, required: true },
  emConfiguracao: { type: Boolean, default: false },
});

const emit = defineEmits(['fechar', 'escolherCanal', 'conferido']);

const CARACTERES_DO_CNPJ = 14;
const CAMPOS = ['broker_id', 'cnpj'];

const { t } = useI18n();
// useAdmin, não useCanManage: credencial e comissão nunca se delegam por função personalizada.
const { isAdmin } = useAdmin();
const base = `justos-${useId()}`;
const prefixo = descritorDe(props.agente.contratado?.modelo)?.prefixo;
const tAcesso = (chave, valores) => t(`${prefixo}.ACESSO.${chave}`, valores);

const acesso = ref(props.agente.contratado?.acesso || null);
const editando = ref(false);
const brokerId = ref('');
const cnpj = ref('');
const comissao = ref(
  acesso.value?.comissao_percentual ?? COMISSAO_DA_JUSTOS.padrao
);
const conferindo = ref(false);
// A pessoa mexeu no ID ou no CNPJ depois da recusa: o anel vermelho sai.
const mexeuDepoisDaRecusa = ref(false);
// O erro de cada campo no último envio, antes de ir ao servidor ({ broker_id: texto, cnpj: texto }).
const errosLocais = ref({});
// A recusa do próprio envio (422 ou sem resposta): { campo, texto }.
const erroDoEnvio = ref(null);
// A conferência dos dados novos que não deu certo enquanto o acesso de antes (conferido) continua guardado.
const tentativaSemTroca = ref(null);
const comissaoSalva = ref(null);
const campos = { broker_id: ref(null), cnpj: ref(null) };
const campoBroker = campos.broker_id;
const campoCnpj = campos.cnpj;

const conferido = computed(() => acesso.value?.estado === 'ok');
const mostraConferido = computed(() => conferido.value && !editando.value);
const podeCancelar = computed(() => conferido.value && editando.value);
const recemCriado = computed(() => props.emConfiguracao && !acesso.value);
// O que a tela julga agora: a tentativa recusada por cima do acesso guardado, ou o próprio acesso.
const julgado = computed(() => tentativaSemTroca.value || acesso.value);
const recusado = computed(() => julgado.value?.estado === 'recusado');
const opcoesComissao = computed(() =>
  opcoesDaComissao(
    t,
    {
      rotulo: `${prefixo}.ACESSO.COMISSAO.OPCAO`,
      dicaDaMenor: `${prefixo}.ACESSO.COMISSAO.MENOR`,
      dicaDaMaior: `${prefixo}.ACESSO.COMISSAO.MAIOR`,
    },
    COMISSAO_DA_JUSTOS
  )
);
const comissaoGravada = computed(() => acesso.value?.comissao_percentual);
const mostraComissaoGravada = computed(
  () => isAdmin.value && Number.isInteger(comissaoGravada.value)
);

// O que a última conferência diz quando não deu certo: o acesso recusado (a Justos julgou), a Justos fora do ar ou o
// pedido que ela não aceitou (não julgou o acesso). Com o acesso de antes guardado, a garantia diz que ele segue.
const FALHA_DO_MOTIVO = {
  indisponivel: 'INDISPONIVEL',
  pedido_invalido: 'PEDIDO_INVALIDO',
};
const falha = computed(() => {
  if (erroDoEnvio.value && !erroDoEnvio.value.campo) {
    return { titulo: erroDoEnvio.value.texto, garantia: '' };
  }
  if (!julgado.value || julgado.value.estado === 'ok') return null;
  const chave = recusado.value
    ? 'RECUSADO'
    : FALHA_DO_MOTIVO[julgado.value.motivo];
  if (!chave) return null;
  const garantia = tentativaSemTroca.value
    ? 'GARANTIA_COM_ANTERIOR'
    : 'GARANTIA';
  return {
    titulo: tAcesso(`${chave}.TITULO`),
    garantia: tAcesso(`${chave}.${garantia}`),
  };
});

const erroDe = campo =>
  errosLocais.value[campo] ||
  (erroDoEnvio.value?.campo === campo ? erroDoEnvio.value.texto : '');
const invalido = campo =>
  Boolean(erroDe(campo)) ||
  (CAMPOS.includes(campo) &&
    recusado.value &&
    !erroDoEnvio.value &&
    !mexeuDepoisDaRecusa.value);

const descricao = (campo, ajuda) =>
  [erroDe(campo) ? `${base}-${campo}-erro` : '', ajuda]
    .filter(Boolean)
    .join(' ');

// Trocar a comissão não apaga o vermelho do ID e do CNPJ recusados.
const mexeu = campo => {
  if (CAMPOS.includes(campo)) mexeuDepoisDaRecusa.value = true;
  errosLocais.value = { ...errosLocais.value, [campo]: '' };
  if (erroDoEnvio.value?.campo === campo) erroDoEnvio.value = null;
};

const focar = campo => campos[campo]?.value?.focus();

// O que falta ou não fecha em cada campo, antes de chamar o servidor.
const conferirLocal = pedido => ({
  broker_id: pedido.broker_id ? '' : tAcesso('BROKER.ERRO'),
  cnpj: (() => {
    if (!pedido.cnpj) return tAcesso('CNPJ.ERRO');
    if (pedido.cnpj.length !== CARACTERES_DO_CNPJ)
      return tAcesso('CNPJ.INCOMPLETO');
    return '';
  })(),
});

// O 422 de campo vazio fala em "login e senha" (texto comum da recusa); aqui, o texto do próprio campo.
const recusaDoEnvio = falhaDoEnvio => {
  const erro = erroDoContratado(t, falhaDoEnvio);
  if (erro.code !== 'acesso_incompleto' || !CAMPOS.includes(erro.campo)) {
    return erro;
  }
  const chave = erro.campo === 'cnpj' ? 'CNPJ.ERRO' : 'BROKER.ERRO';
  return { ...erro, texto: tAcesso(chave) };
};

const limparEdicao = () => {
  brokerId.value = '';
  cnpj.value = '';
  mexeuDepoisDaRecusa.value = false;
  errosLocais.value = {};
  erroDoEnvio.value = null;
  tentativaSemTroca.value = null;
};

const alterar = async () => {
  limparEdicao();
  comissao.value = comissaoGravada.value ?? COMISSAO_DA_JUSTOS.padrao;
  editando.value = true;
  await nextTick();
  focar('broker_id');
};

const cancelar = () => {
  limparEdicao();
  editando.value = false;
};

// -> true quando a conferência não deu certo: os campos ficam escritos, e o foco volta para o primeiro. Com o acesso
// de antes conferido, a recusa não o troca (o servidor também não): a edição continua aberta, com o aviso.
const depoisDoEnvio = resposta => {
  mexeuDepoisDaRecusa.value = false;
  if (resposta?.estado !== 'ok' && conferido.value) {
    tentativaSemTroca.value = resposta;
    return true;
  }
  tentativaSemTroca.value = null;
  acesso.value = resposta;
  emit('conferido', resposta);
  if (resposta?.estado !== 'ok') return true;
  editando.value = false;
  brokerId.value = '';
  cnpj.value = '';
  return false;
};

const conferir = async () => {
  if (conferindo.value) return;
  const pedido = {
    broker_id: brokerId.value.trim(),
    cnpj: caracteresDoCnpj(cnpj.value),
    comissao_percentual: comissao.value,
  };
  errosLocais.value = conferirLocal(pedido);
  const comErro = CAMPOS.find(campo => errosLocais.value[campo]);
  if (comErro) {
    focar(comErro);
    return;
  }
  erroDoEnvio.value = null;
  conferindo.value = true;
  let corrigir = false;
  try {
    const { data } = await ContratadosAPI.conferirAcesso(
      props.agente.id,
      pedido
    );
    corrigir = depoisDoEnvio(data);
  } catch (falhaDoEnvio) {
    erroDoEnvio.value = recusaDoEnvio(falhaDoEnvio);
  } finally {
    conferindo.value = false;
  }
  // Só depois de `conferindo` voltar a false: com o campo desabilitado, o foco não entra.
  if (corrigir) {
    await nextTick();
    focar('broker_id');
  }
};

const salvouComissao = resposta => {
  acesso.value = resposta;
};

// Esc e o clique fora não fecham com o que a pessoa escreveu, nem durante a conferência ou a gravação da comissão (o
// X continua fechando).
const podeFechar = () =>
  !conferindo.value &&
  !comissaoSalva.value?.salvando &&
  !brokerId.value &&
  !cnpj.value;

const temRodape = computed(() =>
  mostraConferido.value ? props.emConfiguracao : isAdmin.value
);

const CAMPO = CLASSE_DO_CAMPO;
const anel = anelDoCampo;
</script>

<template>
  <AgenteGaveta
    :titulo="tAcesso('TITULO')"
    :pode-fechar="podeFechar"
    @fechar="emit('fechar')"
  >
    <div
      class="flex flex-col gap-5"
      :aria-busy="conferindo ? 'true' : undefined"
    >
      <p
        v-if="recemCriado"
        data-acesso-criada
        role="status"
        class="flex items-start gap-3 p-4 m-0 text-sm rounded-2xl bg-n-teal-2 ring-1 ring-inset ring-n-teal-6 text-n-slate-12"
      >
        <span
          class="i-lucide-circle-check size-5 shrink-0 text-n-teal-11"
          aria-hidden="true"
        />
        {{ tAcesso('CRIADA', { nome }) }}
      </p>
      <p
        v-if="emConfiguracao"
        data-passo
        class="m-0 text-base font-semibold text-n-blue-11"
      >
        {{ tAcesso('PASSO') }}
      </p>

      <!-- Conferido: o resultado, a dica do ID e, para o administrador, a comissão; o CNPJ nunca volta para a tela. -->
      <template v-if="mostraConferido">
        <div
          data-acesso-conferido
          role="status"
          class="flex items-start gap-3 p-4 rounded-2xl bg-n-teal-2 ring-1 ring-inset ring-n-teal-6"
        >
          <span
            class="i-lucide-circle-check size-6 shrink-0 text-n-teal-11"
            aria-hidden="true"
          />
          <div class="flex flex-col gap-1">
            <p class="m-0 text-base font-semibold text-n-slate-12">
              {{ tAcesso('CONFERIDO.TITULO') }}
            </p>
            <p class="m-0 text-sm text-n-slate-12">
              {{ tAcesso('CONFERIDO.TEXTO', { nome }) }}
            </p>
          </div>
        </div>
        <div
          class="flex items-center justify-between gap-3 p-4 rounded-2xl bg-n-solid-2 ring-1 ring-inset ring-n-weak"
        >
          <div class="flex flex-col min-w-0 gap-0.5">
            <span class="text-sm text-n-slate-11">
              {{ tAcesso('BROKER.ROTULO') }}
            </span>
            <span
              data-login-dica
              class="text-base font-medium truncate text-n-slate-12"
            >
              {{ acesso.login_dica }}
            </span>
            <span class="text-sm text-n-slate-11">
              {{ tAcesso('CNPJ.GUARDADO') }}
            </span>
          </div>
          <AgenteBotao
            v-if="isAdmin"
            data-alterar-acesso
            variante="contorno"
            :aria-label="tAcesso('ALTERAR_ARIA')"
            @click="alterar"
          >
            {{ tAcesso('ALTERAR') }}
          </AgenteBotao>
        </div>
        <ComissaoDaCorretora
          v-if="mostraComissaoGravada"
          ref="comissaoSalva"
          :agente-id="agente.id"
          :percentual="comissaoGravada"
          :faixa="COMISSAO_DA_JUSTOS"
          :prefixo="prefixo"
          @salva="salvouComissao"
        />
      </template>

      <template v-else>
        <AgenteErro
          v-if="falha"
          data-acesso-erro
          :titulo="falha.titulo"
          :garantia="falha.garantia"
        />
        <p v-else class="m-0 text-base text-n-slate-12">
          {{ tAcesso('EXPLICA', { nome }) }}
        </p>

        <template v-if="isAdmin">
          <div class="flex flex-col gap-1">
            <label
              :for="`${base}-broker_id`"
              class="text-sm font-medium text-n-slate-12"
            >
              {{ tAcesso('BROKER.ROTULO') }}
            </label>
            <input
              :id="`${base}-broker_id`"
              ref="campoBroker"
              v-model="brokerId"
              data-acesso-broker
              autocomplete="off"
              autocapitalize="none"
              autocorrect="off"
              spellcheck="false"
              :disabled="conferindo"
              :aria-invalid="invalido('broker_id') ? 'true' : 'false'"
              :aria-describedby="
                descricao('broker_id', `${base}-broker_id-ajuda`)
              "
              :class="[CAMPO, anel(invalido('broker_id'))]"
              @input="mexeu('broker_id')"
            />
            <CampoErro
              v-if="erroDe('broker_id')"
              :id="`${base}-broker_id-erro`"
              :texto="erroDe('broker_id')"
            />
            <p
              :id="`${base}-broker_id-ajuda`"
              class="m-0 text-sm text-n-slate-11"
            >
              {{ tAcesso('BROKER.AJUDA') }}
            </p>
          </div>

          <div class="flex flex-col gap-1">
            <label
              :for="`${base}-cnpj`"
              class="text-sm font-medium text-n-slate-12"
            >
              {{ tAcesso('CNPJ.ROTULO') }}
            </label>
            <input
              :id="`${base}-cnpj`"
              ref="campoCnpj"
              v-model="cnpj"
              data-acesso-cnpj
              autocomplete="off"
              autocapitalize="characters"
              autocorrect="off"
              spellcheck="false"
              :disabled="conferindo"
              :aria-invalid="invalido('cnpj') ? 'true' : 'false'"
              :aria-describedby="descricao('cnpj', `${base}-cnpj-ajuda`)"
              :class="[CAMPO, anel(invalido('cnpj'))]"
              @input="mexeu('cnpj')"
            />
            <CampoErro
              v-if="erroDe('cnpj')"
              :id="`${base}-cnpj-erro`"
              :texto="erroDe('cnpj')"
            />
            <p :id="`${base}-cnpj-ajuda`" class="m-0 text-sm text-n-slate-11">
              {{ tAcesso('CNPJ.AJUDA') }}
            </p>
          </div>

          <div class="flex flex-col gap-1">
            <label
              :for="`${base}-comissao`"
              class="text-sm font-medium text-n-slate-12"
            >
              {{ tAcesso('COMISSAO.ROTULO') }}
            </label>
            <ChoiceSelect
              v-model="comissao"
              variante="campo"
              data-comissao
              :trigger-id="`${base}-comissao`"
              :aria-label="tAcesso('COMISSAO.ROTULO')"
              :options="opcoesComissao"
              :disabled="conferindo"
              :invalid="Boolean(erroDe('comissao_percentual'))"
              :described-by="
                descricao('comissao_percentual', `${base}-comissao-ajuda`)
              "
              @change="mexeu('comissao_percentual')"
            />
            <CampoErro
              v-if="erroDe('comissao_percentual')"
              :id="`${base}-comissao_percentual-erro`"
              :texto="erroDe('comissao_percentual')"
            />
            <p
              :id="`${base}-comissao-ajuda`"
              class="m-0 text-sm text-n-slate-11"
            >
              {{ tAcesso('COMISSAO.AJUDA') }}
            </p>
          </div>
        </template>
        <p
          v-else
          data-so-admin
          class="flex items-start gap-3 p-4 m-0 text-sm rounded-2xl bg-n-blue-2 ring-1 ring-inset ring-n-blue-6 text-n-slate-12"
        >
          <span
            class="i-lucide-lock size-5 shrink-0 text-n-blue-11"
            aria-hidden="true"
          />
          {{ tAcesso('SO_ADMIN') }}
        </p>
      </template>
    </div>

    <template v-if="temRodape" #rodape>
      <template v-if="mostraConferido">
        <AgenteBotao
          data-ir-para-o-canal
          tamanho="xl"
          bloco
          icone-direita="i-lucide-arrow-right"
          :aria-describedby="`${base}-ultimo-passo`"
          @click="emit('escolherCanal')"
        >
          {{ tAcesso('ESCOLHER_CANAL') }}
        </AgenteBotao>
        <p
          :id="`${base}-ultimo-passo`"
          class="m-0 text-sm text-center text-n-slate-11"
        >
          {{ tAcesso('ULTIMO_PASSO', { nome }) }}
        </p>
      </template>
      <AgenteBotao
        v-else
        data-conferir
        tamanho="xl"
        bloco
        :carregando="conferindo"
        :rotulo-carregando="tAcesso('CONFERINDO')"
        @click="conferir"
      >
        {{ tAcesso('CONFERIR') }}
      </AgenteBotao>
      <button
        v-if="podeCancelar"
        type="button"
        data-cancelar-alteracao
        :disabled="conferindo"
        class="self-center px-3 text-sm font-semibold rounded-lg min-h-11 text-n-blue-11 hover:underline disabled:opacity-60 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="cancelar"
      >
        {{ tAcesso('CANCELAR') }}
      </button>
    </template>
  </AgenteGaveta>
</template>
