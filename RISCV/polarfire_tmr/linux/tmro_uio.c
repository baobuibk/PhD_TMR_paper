// SPDX-License-Identifier: GPL-2.0
/* Polling UIO device that owns the MSS FIC3 clock for its entire lifetime. */
#include <linux/clk.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/mm.h>
#include <linux/platform_device.h>
#include <linux/uio_driver.h>

static void tmro_clock_disable(void *data)
{
	clk_disable_unprepare(data);
}

static int tmro_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct resource *res;
	struct uio_info *info;
	struct clk *clock;
	int ret;

	info = devm_kzalloc(dev, sizeof(*info), GFP_KERNEL);
	if (!info)
		return -ENOMEM;
	res = platform_get_resource(pdev, IORESOURCE_MEM, 0);
	if (!res || resource_size(res) != PAGE_SIZE || !PAGE_ALIGNED(res->start))
		return -EINVAL;
	if (!devm_request_mem_region(dev, res->start, resource_size(res), dev_name(dev)))
		return -EBUSY;
	clock = devm_clk_get(dev, "fic3");
	if (IS_ERR(clock))
		return dev_err_probe(dev, PTR_ERR(clock), "FIC3 clock unavailable\n");
	ret = clk_prepare_enable(clock);
	if (ret)
		return ret;
	ret = devm_add_action_or_reset(dev, tmro_clock_disable, clock);
	if (ret)
		return ret;
	info->name = of_device_is_compatible(dev->of_node, "tmro,ipc-1.0") ? "tmro-ipc" : "tmro-fi";
	info->version = "1.0";
	info->irq = UIO_IRQ_NONE;
	info->mem[0].name = "registers";
	info->mem[0].addr = res->start;
	info->mem[0].size = resource_size(res);
	info->mem[0].memtype = UIO_MEM_PHYS;
	return devm_uio_register_device(dev, info);
}

static const struct of_device_id tmro_match[] = {
	{ .compatible = "tmro,fi-lab-1.0" },
	{ .compatible = "tmro,ipc-1.0" },
	{ }
};
MODULE_DEVICE_TABLE(of, tmro_match);
static struct platform_driver tmro_driver = {
	.probe = tmro_probe,
	.driver = { .name = "tmro-fi-uio", .of_match_table = tmro_match },
};
module_platform_driver(tmro_driver);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("TMR laboratory polling UIO with managed FIC3 clock");
