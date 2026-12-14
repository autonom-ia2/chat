<script setup>
// #3530: na ligação que a agente de IA não pôde atender, o que fazer agora. Todo mundo tem "Escrever para o cliente",
// que já põe uma mensagem pronta na caixa de escrever (nada é enviado sozinho). Quem administra a conta tem o caminho,
// o mesmo da gravação (#3508): sem crédito, a cobrança da OpenAI; sem chave ou chave recusada, a página da chave; e
// lê que a agente volta sozinha depois. A equipe lê quem resolve, pelo nome de quem administra a conta, e tem
// "Avisar {admin}": os administradores recebem o pedido no sino (POST waha_calls/:id/avisar_admin, uma vez por ligação,
// o servidor garante). Depois do toque, o botão dá lugar à confirmação "Avisamos {admin}"; sem resposta boa, a tela diz
// o que fazer.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { emitter } from 'shared/helpers/mitt';
import Button from 'dashboard/components-next/button/Button.vue';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import { usePermissoesDaJornada } from 'dashboard/routes/dashboard/autonomia/agentes/composables/usePermissoesDaJornada';
import { useCaminhosDasLigacoes } from 'dashboard/routes/dashboard/autonomia/agentes/composables/useLigacoesDoAgente';
import { useConversaDaTela, useSoLeitura } from '../conversaDaTela';
import { useQuemAdministra } from './useQuemAdministra';
import { ESCREVER_PARA_O_CLIENTE, primeiroNomeDoCliente } from './ligacao';

const props = defineProps({
  motivo: { type: String, required: true },
  // O nome da agente de IA que não atendeu.
  nome: { type: String, default: '' },
  // O registro da ligação (`call.id`) e se o administrador já foi avisado (`call.adminAvisado`, de qualquer pessoa).
  callId: { type: [Number, String], default: null },
  avisado: { type: Boolean, default: false },
  // #3606 (P12): alguém já escreveu ao cliente depois da ligação. "Escrever" continua, mas não é mais o urgente.
  jaRespondido: { type: Boolean, default: false },
});

const { t } = useI18n();
const { podeColocarChave } = usePermissoesDaJornada();
const { resolverAChave } = useCaminhosDasLigacoes();
const soLeitura = useSoLeitura();
const conversa = useConversaDaTela();
const quemAdministra = useQuemAdministra();

// Chaves por extenso: a trava de i18n confere cada uma.
const TEXTO = {
  sem_chave: 'LIGACAO_NO_PAINEL.CONVERSA.IA_COLOCAR_CHAVE',
  sem_credito: 'LIGACAO_NO_PAINEL.CONVERSA.IA_POR_CREDITO',
  chave_invalida: 'LIGACAO_NO_PAINEL.CONVERSA.IA_TROCAR_CHAVE',
};
const DEPOIS = {
  sem_chave: 'LIGACAO_NO_PAINEL.CONVERSA.IA_DEPOIS_DA_CHAVE',
  sem_credito: 'LIGACAO_NO_PAINEL.CONVERSA.IA_DEPOIS_DO_CREDITO',
  chave_invalida: 'LIGACAO_NO_PAINEL.CONVERSA.IA_DEPOIS_DA_TROCA',
};
const SO_ADMIN = {
  sem_chave: 'LIGACAO_NO_PAINEL.CONVERSA.IA_SO_ADMIN_CHAVE',
  sem_credito: 'LIGACAO_NO_PAINEL.CONVERSA.IA_SO_ADMIN_CREDITO',
  chave_invalida: 'LIGACAO_NO_PAINEL.CONVERSA.IA_SO_ADMIN_TROCA',
};
const ICONE = {
  sem_chave: 'i-lucide-key-round',
  sem_credito: 'i-lucide-wallet',
  chave_invalida: 'i-lucide-key-round',
};
const conhecido = computed(() => Boolean(TEXTO[props.motivo]));
const texto = computed(() =>
  conhecido.value && podeColocarChave.value ? t(TEXTO[props.motivo]) : ''
);
// Quem não pode resolver lê quem resolve, pelo nome, em vez de ficar sem caminho.
const paraAEquipe = computed(() => conhecido.value && !podeColocarChave.value);

// "Avisar {admin}": só quem opera a conversa (quem só lê não avisa) e com o registro da ligação.
const podeAvisar = computed(() => !soLeitura.value && Boolean(props.callId));
const avisando = ref(false);
const avisou = ref(false);
const avisoFalhou = ref(false);
const jaAvisado = computed(() => props.avisado || avisou.value);
const avisar = async () => {
  if (avisando.value || jaAvisado.value) return;
  avisando.value = true;
  avisoFalhou.value = false;
  try {
    await LigacoesWahaAPI.avisarAdmin(props.callId);
    avisou.value = true;
  } catch {
    avisoFalhou.value = true;
  } finally {
    avisando.value = false;
  }
};
const rotuloDoAviso = computed(() => {
  if (avisando.value) return t('LIGACAO_NO_PAINEL.CONVERSA.IA_AVISANDO');
  return t('LIGACAO_NO_PAINEL.CONVERSA.IA_AVISAR_ADMIN', {
    admin: quemAdministra.value,
  });
});

// "Escrever para o cliente": a mensagem pronta na caixa de escrever desta conversa, em "Responder". Nada é enviado.
// A agente parou: a mensagem não pede para o cliente ligar de novo (ninguém atenderia), pede para ele escrever.
const escrever = () => {
  const nome = primeiroNomeDoCliente(conversa.value?.meta?.sender?.name);
  emitter.emit(ESCREVER_PARA_O_CLIENTE, {
    texto: nome
      ? t('LIGACAO_NO_PAINEL.CARTAO.RASCUNHO_PARADA', { nome })
      : t('LIGACAO_NO_PAINEL.CARTAO.RASCUNHO_PARADA_SEM_NOME'),
  });
};
</script>

<template>
  <div class="flex flex-col items-start gap-1 ps-[52px]">
    <Button
      v-if="!soLeitura"
      :label="t('LIGACAO_NO_PAINEL.CARTAO.ESCREVER_PARA_O_CLIENTE')"
      icon="i-lucide-message-circle"
      size="sm"
      :variant="jaRespondido ? 'outline' : 'solid'"
      :color="jaRespondido ? 'slate' : 'blue'"
      class="!h-11 my-1"
      data-escrever-para-o-cliente
      @click="escrever"
    />
    <template v-if="texto">
      <button
        type="button"
        class="flex flex-wrap items-center gap-x-1.5 min-h-11 text-start leading-[18px] text-[13px] font-medium text-[#027EB5] dark:text-[#53BDEB] hover:underline focus-visible:underline"
        data-resolver-da-ia
        @click="resolverAChave(motivo)"
      >
        <span
          :class="ICONE[motivo]"
          class="size-4 shrink-0"
          aria-hidden="true"
        />
        {{ texto }}
        <span
          v-if="motivo === 'sem_credito'"
          class="i-lucide-external-link size-3.5 shrink-0"
          aria-hidden="true"
        />
      </button>
      <p
        class="m-0 pb-1 text-[13px] leading-[18px] text-[#0A0A0A]/70 dark:text-[#FAFAFA]/70"
        data-depois-volta
      >
        {{ t(DEPOIS[motivo], { nome }) }}
      </p>
    </template>
    <template v-else-if="paraAEquipe">
      <p
        class="m-0 py-1 text-[13px] leading-[18px] text-[#0A0A0A]/70 dark:text-[#FAFAFA]/70"
        data-avise-o-admin
      >
        {{ t(SO_ADMIN[motivo], { admin: quemAdministra, nome }) }}
      </p>
      <!-- Avisado: uma confirmação (check verde e texto escuro), não um botão desligado. -->
      <p
        v-if="podeAvisar && jaAvisado"
        role="status"
        class="flex items-center gap-1.5 m-0 min-h-11 text-[13px] font-medium leading-[18px] text-[#0A0A0A] dark:text-[#FAFAFA]"
        data-avisamos
      >
        <span
          class="i-lucide-circle-check size-4 shrink-0 text-[#008069] dark:text-[#21C063]"
          aria-hidden="true"
        />
        {{
          t('LIGACAO_NO_PAINEL.CONVERSA.IA_AVISAMOS', { admin: quemAdministra })
        }}
      </p>
      <Button
        v-else-if="podeAvisar"
        :label="rotuloDoAviso"
        icon="i-lucide-bell"
        :is-loading="avisando"
        size="sm"
        variant="outline"
        color="slate"
        class="!h-11 my-1"
        data-avisar-admin
        @click="avisar"
      />
      <p
        v-if="avisoFalhou"
        role="alert"
        class="m-0 pb-1 text-[13px] leading-[18px] text-n-ruby-11"
        data-aviso-falhou
      >
        {{
          t('LIGACAO_NO_PAINEL.CONVERSA.IA_AVISO_FALHOU', {
            admin: quemAdministra,
          })
        }}
      </p>
    </template>
  </div>
</template>
