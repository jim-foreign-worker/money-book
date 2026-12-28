// revenuecat-cleanup 의 계산 부분. 테스트: node --test supabase/tests/revenuecat_cleanup_test.ts

/** RevenueCat 에서 고객을 지운다. 지워졌거나 원래 없으면 true, 다시 해야 하면 false. */
export async function deleteCustomer(id: string, secretKey: string, send: typeof fetch = fetch): Promise<boolean> {
  try {
    const res = await send(`https://api.revenuecat.com/v1/subscribers/${encodeURIComponent(id)}`, {
      method: 'DELETE',
      headers: { Authorization: `Bearer ${secretKey}`, Accept: 'application/json' },
    });
    await res.body?.cancel();
    return res.ok || res.status === 404;
  } catch {
    return false;
  }
}
