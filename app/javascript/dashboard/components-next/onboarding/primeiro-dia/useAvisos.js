import { computed, onMounted, ref } from 'vue';
import { useStore } from 'vuex';
import { requestPushPermissions } from 'dashboard/helper/pushHelper';

// Sem estes dois, o navegador só avisa quando passam uma conversa para ela.
const DE_CLIENTE = [
  'push_conversation_creation',
  'push_assigned_conversation_new_message',
];

const temAvisos = () =>
  'serviceWorker' in navigator &&
  'PushManager' in window &&
  'Notification' in window &&
  Boolean(window.chatwootConfig?.vapidPublicKey);

// O navegador ainda não perguntou.
export const podePedirAvisos = () =>
  temAvisos() && window.Notification.permission === 'default';

// Os avisos do navegador e, junto, os da plataforma que falam de cliente.
// estado: perguntar | ligou | nao (ela tocou e não deu) | sem (este aparelho
// já entrou sem avisos)
export const useAvisos = () => {
  const store = useStore();
  const semAvisos = !temAvisos() || Notification.permission === 'denied';
  const naoDeu = ref(false);
  const permitiu = ref(!semAvisos && Notification.permission === 'granted');

  const escolhidos = () =>
    store.getters['userNotificationSettings/getSelectedPushFlags'];
  const avisaDeCliente = computed(() =>
    DE_CLIENTE.every(aviso => escolhidos()?.includes(aviso))
  );
  const estado = computed(() => {
    if (semAvisos) return 'sem';
    if (naoDeu.value) return 'nao';
    return permitiu.value && avisaDeCliente.value ? 'ligou' : 'perguntar';
  });

  const carregar = () => store.dispatch('userNotificationSettings/get');

  const desistir = () => {
    naoDeu.value = true;
  };
  // Soma ao que ela já escolheu; sem saber o que é, não grava por cima.
  const guardar = async () => {
    try {
      if (!escolhidos()) await carregar();
      await store.dispatch('userNotificationSettings/update', {
        selectedEmailFlags:
          store.getters['userNotificationSettings/getSelectedEmailFlags'],
        selectedPushFlags: [...new Set([...escolhidos(), ...DE_CLIENTE])],
      });
      permitiu.value = true;
    } catch {
      desistir();
    }
  };

  onMounted(() => {
    if (!semAvisos) carregar();
  });

  return {
    estado,
    ligar: () =>
      requestPushPermissions({ onSuccess: guardar, onFail: desistir }),
  };
};
